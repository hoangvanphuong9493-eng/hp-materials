# encoding: UTF-8
require 'json'

module HP
  module Materials
    # Ghi nhớ màu đã đổ cho từng tủ / group và tự đổ lại khi plugin khác vẽ lại / đặt lại vật liệu
    # (vd. One Click đổi kích thước).
    #
    # Neo (anchor) = tủ One Click (group có fuji_dict comp_type = FujiFrame) ngoài cùng trên đường
    # dẫn đã click; nếu không phải tủ One Click thì là group/component ngoài cùng.
    # Luật màu lưu theo "khóa nhận diện" (PathKey: sheet_id, node_id, origin của mặt...) chứ không
    # theo chỉ số, nên One Click vẽ lại / đổi thứ tự / thêm lỗ liên kết vẫn đổ lại đúng từng tấm.
    #
    # Nguyên tắc: từ các luật, tính MÀU MONG ĐỢI của từng mặt / group (dùng đúng hàm tìm đích và cách
    # duyệt của lúc đổ thật), rồi chỉ sửa đúng những chỗ lệch. Kiểm tra và đổ lại vì vậy luôn khớp nhau.
    #  - Bộ nhớ màu CHỈ đổi khi người dùng chủ động đổ / xóa (công cụ HP, hoặc Paint Bucket của SketchUp).
    #  - Mọi thay đổi khác (One Click vẽ lại, HP LINK làm liên kết...) được đưa về đúng màu đã nhớ.
    #  - Tấm mới trong tủ đã đổ cả tủ -> lấy màu cả tủ; mặt dán cạnh, layer riêng, phụ kiện: không đụng.
    # Mỗi tủ / đối tượng độc lập: tủ mới (kể cả tạo lại đúng chỗ tủ cũ, hay đặt vào group đã đổ màu)
    # luôn để màu mặc định; màu chỉ đổ lại cho đúng đối tượng đã được đổ.
    # Plugin chỉ ghi vào từ điển riêng 'HP_Materials', KHÔNG sửa fuji_dict của One Click.
    module Keeper
      DICT          = 'HP_Materials'.freeze
      KEY           = 'rules'.freeze
      HIST_KEY      = 'hist'.freeze # tên các vật liệu plugin đã từng đổ cho tủ này
      MAX_HIST      = 200
      MAX_RULES     = 1000
      DELAY         = 0.4  # giây, chờ plugin kia làm xong hẳn mới kiểm tra
      MAX_DEPTH     = 14
      MAX_LEARN     = 300  # số luật mặt tối đa thêm khi ghi nhớ 1 lần đổ bằng Paint Bucket
      MAX_TRIES     = 3    # số lần sửa liên tiếp tối đa cho 1 chỗ bị plugin khác đổi lại liên tục

      @anchors  = {}
      @attached = {}
      @stubborn = {} # entityID anchor => { khóa chi tiết => số lần đã sửa liên tiếp }
      @known    = {} # entityID anchor => { keys: {khóa => true}, geo:, mat: {mã ổn định => vật liệu} }
      @parsed   = {}.compare_by_identity # anchor => [chuỗi JSON, luật đã đọc] (đổi luật cũ 1 lần)
      @manual   = false # thay đổi vừa rồi làm bằng Paint Bucket của SketchUp
      @manual_now = false
      @timer    = nil
      @busy     = false

      class ModelWatcher < Sketchup::ModelObserver
        def onTransactionCommit(model)
          Keeper.note_commit(model)
          Keeper.schedule(model)
        rescue StandardError
          nil
        end

        # Undo / Redo: chỉ cập nhật mốc, không đổ lại màu
        def onTransactionUndo(model)
          Keeper.schedule_rescan(model)
        rescue StandardError
          nil
        end

        def onTransactionRedo(model)
          Keeper.schedule_rescan(model)
        rescue StandardError
          nil
        end
      end

      class AppWatcher < Sketchup::AppObserver
        def onNewModel(model)
          UI.start_timer(0.5, false) { Keeper.attach(model) }
        end

        def onOpenModel(model)
          UI.start_timer(0.5, false) { Keeper.attach(model) }
        end
      end

      @watcher = ModelWatcher.new

      # ---------- đọc cấu trúc (chỉ đọc, không dùng Group#entities để tránh tự make unique)
      def self.read_entities(instance)
        instance.definition.entities
      end

      def self.container?(e)
        Picker.container?(e)
      end

      # Cùng 1 entity SketchUp (không phụ thuộc đối tượng Ruby bao ngoài nó)
      def self.same?(a, b)
        return true if a.equal?(b)
        return false unless a && b && a.respond_to?(:entityID) && b.respond_to?(:entityID)
        a.valid? && b.valid? && a.entityID == b.entityID
      rescue StandardError
        false
      end

      def self.anchor?(e)
        container?(e) && e.valid? && !e.attribute_dictionary(DICT).nil?
      end

      # ---------- luật màu: { 'q' => [[khóa, khóa phụ, chỉ số], ...], 'k' => 'face'|'container', 'm' => tên | nil }
      def self.parse_rules(json, anchor)
        raw = JSON.parse(json.to_s)
        return [] unless raw.is_a?(Array)
        raw.map do |r|
          next nil unless r.is_a?(Hash)
          next r if r['q'].is_a?(Array)
          next nil unless r['p'].is_a?(Array) # luật của bản <= 1.7 (đường dẫn chỉ số)
          { 'q' => PathKey.from_indices(anchor, r['p']), 'k' => r['k'], 'm' => r['m'] }
        end.compact
      rescue StandardError
        []
      end

      def self.load_rules(anchor)
        json = anchor.get_attribute(DICT, KEY, '[]')
        cached = @parsed[anchor]
        return cached[1].dup if cached && cached[0] == json
        rules = parse_rules(json, anchor)
        @parsed[anchor] = [json, rules]
        rules.dup
      end

      def self.save_rules(anchor, rules)
        json = JSON.generate(rules)
        anchor.set_attribute(DICT, KEY, json)
        @parsed[anchor] = [json, rules.dup]
      end

      def self.rules_count(anchor)
        load_rules(anchor).size
      end

      # Lịch sử vật liệu đã đổ (kể cả vật liệu trong luật hiện tại). Dùng để phân biệt:
      #  - mặt bị đổi về Default / về vật liệu CŨ đã từng đổ -> plugin khác trả về (vd. HP LINK làm
      #    liên kết khôi phục band_prev_material) -> đổ lại màu đúng;
      #  - mặt được đổ vật liệu MỚI hoàn toàn -> người dùng tự đổi -> học lại.
      def self.history(anchor, rules)
        list = JSON.parse(anchor.get_attribute(DICT, HIST_KEY, '[]').to_s)
        list = [] unless list.is_a?(Array)
        (list + rules.map { |r| r['m'] }).compact.uniq
      rescue StandardError
        rules.map { |r| r['m'] }.compact.uniq
      end

      def self.add_history(anchor, names)
        names = Array(names).compact
        list = history(anchor, [])
        merged = (list + names).uniq.last(MAX_HIST)
        # Luôn tạo mục lịch sử (kể cả rỗng): đối tượng có lịch sử không bị coi là ghi nhớ từ bản cũ
        return if merged == list && !anchor.get_attribute(DICT, HIST_KEY).nil?
        anchor.set_attribute(DICT, HIST_KEY, JSON.generate(merged))
      end

      # kind 'skip' = trả chi tiết về cho One Click / người dùng: không đổ, không xóa, không kiểm tra
      def self.add_rule(rules, steps, kind, name)
        if kind == 'container' || kind == 'skip'
          rules.reject! { |r| PathKey.prefix?(steps, r['q']) } # luật mới ghi đè cả cây con
        else
          rules.reject! { |r| r['k'] == 'face' && PathKey.same_target?(steps, r['q']) }
        end
        rules << { 'q' => steps, 'k' => kind, 'm' => name }
        rules.shift(rules.size - MAX_RULES) if rules.size > MAX_RULES
        rules
      end

      # ---------- chọn neo
      # Đường dẫn đầy đủ từ gốc model (thêm các group đang mở để chỉnh sửa nếu cần)
      def self.full_chain(model, chain)
        ap = (model.active_path || []).to_a
        return chain if ap.empty? || chain.empty?
        i = ap.index { |a| same?(a, chain.first) } # đường dẫn đã tính từ gốc (hoặc từ 1 cấp đang mở)
        i ? ap[0...i] + chain : ap + chain
      end

      # Neo = đối tượng GẦN NHẤT đang quản lý màu của chi tiết: tủ One Click hoặc đối tượng đã có ghi nhớ
      # riêng ở trong cùng (tủ nằm trong khung / group khác vẫn tự quản lý màu của nó). Nếu không có
      # thì là group / component ngoài cùng.
      def self.anchor_index(full)
        conts = full.each_index.select { |i| container?(full[i]) }
        return nil if conts.empty?
        conts.reverse.find { |i| anchor?(full[i]) || PathKey.frame?(full[i]) } || conts.first
      end

      # Gọi trong cùng operation với lúc đổ / xóa màu (sau khi đã gán vật liệu)
      # chain = [gốc, ..., đích] sau khi đổ / xóa; ai = vị trí neo (tủ) trong chain;
      # seed = vật liệu của tủ TRƯỚC khi đổ / xóa.
      # Xóa màu cũng được ghi nhớ (luật "xóa màu"), để One Click / HP LINK đổi kích thước xong
      # mà màu cũ hiện lại thì plugin xóa lại.
      # old = tên các vật liệu đang có trên đối tượng TRƯỚC khi đổ / xóa (Keeper.materials_in)
      def self.after_paint(chain, ai, kind, material, seed = nil, old = [])
        steps = PathKey.steps_for_chain(chain[ai..-1])
        unless steps # đường dẫn bị đứt: tự dò lại chi tiết trong neo
          found = PathKey.find_chain(chain[ai], chain.last)
          steps = found && PathKey.steps_for_chain(found)
        end
        unless steps
          puts "[#{PLUGIN_NAME}] khong ghi nho duoc mau: khong tim thay chi tiet trong #{chain[ai].name}"
          Sketchup.status_text = 'Hp materials: KHÔNG ghi nhớ được màu vừa đổ (xem Ruby Console)'
          return false
        end
        record(chain[ai], steps, kind.to_s, material, chain.last, seed, old)
        # Tủ One Click nằm bên trong đối tượng vừa đổ / xóa: mỗi tủ ghi nhớ riêng màu của nó
        frames_inside(chain.last).each do |f|
          record(f, [], 'container', material, f, nil, old) unless same?(f, chain[ai])
        end
        true
      rescue StandardError => e
        puts "[#{PLUGIN_NAME}] ghi nho mau loi: #{e.class}: #{e.message}"
      end

      def self.frames_inside(root, depth = 0, out = [])
        return out unless container?(root) && root.valid? && depth <= MAX_DEPTH
        read_entities(root).each do |e|
          next unless container?(e)
          if PathKey.frame?(e)
            out << e
          else
            frames_inside(e, depth + 1, out)
          end
        end
        out
      end

      # Tên mọi vật liệu đang có trên đối tượng (mặt trước/sau + group/component bên trong)
      def self.materials_in(entity, depth = 0, out = {})
        return out.keys unless entity && entity.valid? && depth <= MAX_DEPTH
        if entity.is_a?(Sketchup::Face)
          unless PathKey.band_face?(entity)
            out[entity.material.name] = true if entity.material
            out[entity.back_material.name] = true if entity.back_material
          end
        elsif container?(entity)
          out[entity.material.name] = true if entity.material
          read_entities(entity).each do |e|
            materials_in(e, depth + 1, out) if e.is_a?(Sketchup::Face) || container?(e)
          end
        end
        out.keys
      rescue StandardError
        out.keys
      end

      def self.record(anchor, steps, kind, material, target = nil, seed = nil, old = [])
        forget_nested(target, anchor) if kind == 'container' && target && container?(target)
        rules = load_rules(anchor)
        # Vật liệu cũ (luật bị thay + vật liệu vừa bị đổ đè / xóa) vào lịch sử: nếu sau này plugin
        # khác / One Click gán lại chúng thì là "bị trả về", không phải người dùng đổ mới.
        add_history(anchor, rules.map { |r| r['m'] } + Array(old))
        # Neo mới mà tủ đang có màu (vd. đã đổ cả group bên ngoài): giữ màu đó làm màu cả tủ
        seed ||= anchor.material
        if rules.empty? && seed && !anchor.attribute_dictionary(DICT)
          rules << { 'q' => [], 'k' => 'container', 'm' => seed.name }
        end
        rules = add_rule(rules, steps, kind, material ? material.name : nil)
        save_rules(anchor, rules)
        add_history(anchor, [seed && seed.name, material && material.name])
        register(anchor)
        remember(anchor)
      end

      # Bỏ toàn bộ ghi nhớ của 1 neo (trả tủ về cho One Click quản lý hoàn toàn)
      def self.forget(anchor)
        return unless anchor.valid?
        anchor.attribute_dictionary(DICT) && anchor.attribute_dictionaries.delete(DICT)
        @known.delete(anchor.entityID)
        @stubborn.delete(anchor.entityID)
        @parsed.delete(anchor)
        unregister(anchor)
      end

      # Bỏ ghi nhớ của mọi neo nằm trong root (kể cả root), trừ keep
      def self.forget_nested(root, keep = nil, depth = 0)
        return unless root && container?(root) && root.valid? && depth <= MAX_DEPTH
        forget(root) if anchor?(root) && !same?(root, keep)
        read_entities(root).each do |e|
          forget_nested(e, keep, depth + 1) if container?(e)
        end
      end

      # ---------- danh sách neo theo model
      def self.register(anchor)
        list = (@anchors[anchor.model.guid] ||= [])
        list << anchor unless list.any? { |a| same?(a, anchor) }
      end

      def self.unregister(anchor)
        list = @anchors[anchor.model.guid]
        list.reject! { |a| !a.valid? || same?(a, anchor) } if list
      end

      def self.anchors(model)
        list = (@anchors[model.guid] ||= [])
        list.select!(&:valid?)
        list
      end

      def self.scan(model)
        found = []
        scan_entities(model.entities, found, 0)
        @anchors[model.guid] = found
        # Đọc luật ngay lúc mở file (cấu trúc còn nguyên) để đổi luật cũ v1.7 sang khóa nhận diện
        found.each { |a| load_rules(a); remember(a) } # mốc ban đầu
        found
      end

      def self.scan_entities(entities, found, depth)
        return if depth > MAX_DEPTH
        entities.each do |e|
          next unless container?(e)
          found << e if e.attribute_dictionary(DICT)
          scan_entities(read_entities(e), found, depth + 1)
        end
      end

      # Tìm nhanh neo mới (vd. tủ vừa copy) ở cấp ngoài cùng và cấp đang mở
      def self.discover(model, deep = false)
        fresh = []
        known = anchors(model).dup
        candidates =
          if deep
            found = []
            scan_entities(model.entities, found, 0)
            found
          else
            [model.entities, model.active_entities].uniq.flat_map do |ents|
              ents.select { |e| container?(e) && e.attribute_dictionary(DICT) }
            end
          end
        candidates.each do |e|
          next if known.any? { |a| same?(a, e) } || fresh.any? { |a| same?(a, e) }
          next if load_rules(e).empty?
          register(e)
          fresh << e
        end
        fresh
      end

      def self.attach(model)
        return unless model
        guid = model.guid
        return if @attached[guid].equal?(model) # mở lại cùng file => đối tượng Model mới, phải gắn lại
        model.add_observer(@watcher)
        @attached[guid] = model
        scan(model)
      rescue StandardError => e
        puts "[#{PLUGIN_NAME}] attach loi: #{e.class}: #{e.message}"
      end

      # ---------- mốc cấu trúc
      def self.baseline(anchor)
        acc = analyze(nil, anchor, [], nil)
        { keys: acc[:keys], geo: geo_of(anchor, acc), mat: acc[:mat] }
      end

      # Chữ ký hình học: số chi tiết + kích thước bao -> đổi khi tủ đổi kích thước
      def self.geo_of(anchor, acc)
        b = anchor.definition.bounds
        "#{acc[:nodes]}|#{(b.diagonal * 100).round}"
      rescue StandardError
        acc[:nodes].to_s
      end

      def self.remember(anchor, info = nil)
        info ||= baseline(anchor)
        @known[anchor.entityID] = info
      rescue StandardError => e
        puts "[#{PLUGIN_NAME}] remember loi: #{e.class}: #{e.message}"
      end

      # ---------- tự động giữ màu
      # Công cụ đang dùng là Paint Bucket của SketchUp => thay đổi màu là do người dùng tự đổ
      PAINT_TOOL_ID = 21_074

      def self.native_paint?(model)
        tools = model.tools
        tools.active_tool_name.to_s == 'PaintTool' ||
          (tools.respond_to?(:active_tool_id) && tools.active_tool_id == PAINT_TOOL_ID)
      rescue StandardError
        false
      end

      def self.note_commit(model)
        @manual = true if !@busy && native_paint?(model)
      end

      def self.schedule(model)
        return if @busy
        if !Settings.keep || Array(@anchors[model.guid]).empty?
          @manual = false # không kiểm tra lần này -> bỏ dấu "Paint Bucket", tránh áp nhầm lần sau
          return
        end
        UI.stop_timer(@timer) if @timer
        @timer = UI.start_timer(DELAY, false) do
          @timer = nil
          check_and_restore(model)
        end
      end

      def self.schedule_rescan(model)
        return if @busy
        UI.stop_timer(@timer) if @timer
        @timer = UI.start_timer(DELAY, false) do
          @timer = nil
          @manual = false
          @stubborn.clear
          scan(model)
        end
      end

      def self.manual?
        @manual_now
      end

      def self.check_and_restore(model)
        return if @busy || !Settings.keep
        @manual_now = @manual
        @manual = false
        list = (@anchors[model.guid] ||= [])
        died = list.any? { |a| !a.valid? }
        # Có tủ bị xóa (One Click đổi kích thước bằng cách tạo group mới + chép thuộc tính sang):
        # quét cả model để tìm group mới mang ghi nhớ màu, không chỉ ở cấp ngoài cùng.
        newcomers = discover(model, died)
        plans = anchors(model).map do |a|
          # Đối tượng mới mang sẵn ghi nhớ màu (chép từ tủ cũ / bản copy): chưa có mốc -> đổ lại đúng
          # màu đã nhớ. Tủ mới hoàn toàn không có ghi nhớ -> không nằm trong danh sách -> mặc định.
          newcomers.any? { |n| same?(n, a) } ? plan_for(model, a, nil, nil) : plan_for(model, a)
        end.compact
        return if plans.empty?
        run_plans(model, plans, 'HP Giữ màu', true) # transparent: gộp chung Undo với thao tác vừa rồi
        Sketchup.status_text = 'Hp materials: đã giữ lại màu đã đổ'
      rescue StandardError => e
        puts "[#{PLUGIN_NAME}] giu mau loi: #{e.class}: #{e.message}"
      ensure
        @manual_now = false
      end

      # Màu MONG ĐỢI của từng mặt / group trong neo: mô phỏng đúng việc đổ lần lượt mọi luật
      # (cùng hàm tìm đích PathKey.resolve và cùng cách duyệt Painter.visit với lúc đổ thật),
      # nên kiểm tra và đổ lại không bao giờ lệch nhau.  -> [ {entityID => [tên | nil, chỉ số luật]}, skip ]
      def self.expected(model, anchor, rules)
        cache = {}
        skip = rules.select { |r| r['k'] == 'skip' }.flat_map { |r| PathKey.resolve(anchor, r['q'], cache).map(&:last) }
        opts = { skip: skip, own_only: true }
        exp = {}
        targets = {} # entityID các đích người dùng đổ trực tiếp (không phải phần nằm bên trong)
        rules.each_with_index do |r, k|
          next if r['k'] == 'skip'
          name = r['m']
          next if name && model.materials[name].nil? # vật liệu đã bị xóa khỏi model
          PathKey.resolve(anchor, r['q'], cache).each do |ch|
            t = ch.last
            next if r['k'] == 'face' ? !t.is_a?(Sketchup::Face) : !container?(t)
            if name.nil? # xóa màu: các group bao ngoài cũng về mặc định (như Painter.clear_containers)
              ch[0...-1].each { |c| exp[c.entityID] = [nil, k] if container?(c) && !Painter.locked?(c) }
            end
            targets[t.entityID] = true
            Painter.visit(t, opts) { |e| exp[e.entityID] = [name, k] }
          end
        end
        [exp, skip, targets]
      end

      # Duyệt cây con của neo: mốc (entityID, khóa, vật liệu) và các chỗ lệch so với màu mong đợi
      def self.analyze(model, anchor, rules, known)
        exp, skip, targets = model && !rules.empty? ? expected(model, anchor, rules) : [{}, [], {}]
        acc = { nodes: 0, fresh: 0, keys: {}, mat: {}, info: {}, bad: [], newc: [],
                totals: Hash.new(0), exp: exp, targets: targets }
        note(anchor, [], acc)
        walk(anchor, anchor, [], known, skip, acc, 0)
        acc
      end

      # Mã ổn định của 1 chi tiết: khóa + chỉ số từng cấp. Không đổi khi SketchUp / plugin Make Unique
      # (entityID thì đổi), nên dùng để so trước / sau một lần đổ bằng Paint Bucket.
      def self.uid(sp)
        "#{PathKey.join(sp)}|#{sp.map { |st| st[2] }.join('.')}"
      end

      def self.note(e, sp, acc)
        id = e.entityID
        name = e.material ? e.material.name : nil
        u = uid(sp)
        acc[:mat][u] = name
        acc[:info][u] = [e, sp]
        want = acc[:exp][id]
        return unless want
        acc[:totals][want[1]] += 1 if e.is_a?(Sketchup::Face)
        return if name == want[0]
        acc[:bad] << { ent: e, id: id, sp: sp, want: want[0], have: name }
      end

      def self.walk(anchor, node, path, known, skip, acc, depth)
        return if depth > MAX_DEPTH
        list = read_entities(node).to_a
        steps = PathKey.steps_of(list)
        body = PathKey.part?(node) ? PathKey.body_layers(node) : nil
        plain = !PathKey.frame?(anchor)
        skip_ids = acc[:skip_ids] ||= skip.map(&:entityID)
        list.each_with_index do |e, i|
          st = steps[i]
          next unless st
          next if skip_ids.include?(e.entityID) # chi tiết đã trả về cho One Click
          # layer riêng / phụ kiện của One Click, tủ khác, đối tượng có ghi nhớ riêng: không liên quan
          # (trừ khi chính nó được người dùng đổ trực tiếp -> có màu mong đợi)
          if (PathKey.protected?(e, node, body) || independent?(anchor, e)) && !acc[:targets][e.entityID]
            next
          end
          sp = path + [st]
          key = PathKey.join(sp)
          # chi tiết MỚI = khóa chưa từng có (không dựa vào entityID: Make Unique đổi entityID)
          fresh = known && known[:keys] && !known[:keys][key]
          if container?(e)
            # Group thường (không phải tủ One Click): đối tượng mới đặt vào (khóa chưa từng có)
            # không liên quan tới màu của group -> ghi luật "bỏ qua", không đổ màu lên nó.
            if plain && fresh && !acc[:targets][e.entityID]
              acc[:newc] << sp
              next
            end
            next if Painter.locked?(e)
          elsif PathKey.band_face?(e)
            next # mặt dán cạnh: màu chỉ của One Click / HP LINK
          end
          acc[:nodes] += 1
          acc[:fresh] += 1 if fresh
          acc[:keys][key] = true
          note(e, sp, acc)
          walk(anchor, e, sp, known, skip, acc, depth + 1) if container?(e)
        end
      end

      # Tủ One Click khác hoặc đối tượng có ghi nhớ riêng nằm bên trong neo: tự quản lý, không liên quan
      def self.independent?(anchor, e)
        return false if !container?(e) || same?(e, anchor)
        !e.attribute_dictionary(DICT).nil? || PathKey.frame?(e)
      end

      # Chỗ bị đổi lại liên tục (plugin khác cứ gán lại ngay sau khi sửa): sửa tối đa MAX_TRIES lần
      # liên tiếp rồi thôi, chỉ riêng chỗ đó -> không giằng co và không ảnh hưởng phần còn lại của tủ.
      def self.take_tries(id, bad)
        tries = (@stubborn[id] ||= {})
        now_bad = {}
        out = bad.select do |b|
          # khóa + chỉ số từng cấp: duy nhất cho từng chi tiết (nhiều mặt có thể chung khóa)
          k = "#{PathKey.join(b[:sp])}|#{b[:sp].map { |st| st[2] }.join('.')}"
          now_bad[k] = true
          n = tries[k].to_i
          tries[k] = n + 1 if n < MAX_TRIES
          n < MAX_TRIES
        end
        tries.delete_if { |k, _| !now_bad[k] }
        out
      end

      # Phân tích 1 neo và quyết định cần làm gì (nil = không làm gì).
      #  - Người dùng đổ bằng Paint Bucket của SketchUp: ghi nhớ đúng những gì vừa đổi.
      #  - Mọi thay đổi khác (One Click, HP LINK, plugin khác...): đưa về đúng màu đã ghi nhớ.
      # Bộ nhớ màu chỉ thay đổi khi người dùng chủ động đổ / xóa (công cụ HP hoặc Paint Bucket).
      def self.plan_for(model, anchor, rules = nil, known = :auto)
        rules ||= load_rules(anchor)
        return nil if rules.empty?

        id = anchor.entityID
        known = @known[id] if known == :auto
        acc = analyze(model, anchor, rules, known)
        geo = geo_of(anchor, acc)
        @known[id] = { keys: acc[:keys], geo: geo, mat: acc[:mat] }
        # Paint Bucket không bao giờ đổi hình học: có chi tiết mới / đổi kích thước => do plugin khác
        structural = known.nil? || acc[:fresh] > 0 || (known[:geo] && known[:geo] != geo)
        # (Make Unique khi người dùng mở 1 group copy để sửa KHÔNG tính là thay đổi cấu trúc)
        @stubborn.delete(id) if structural

        plan = { anchor: anchor, rules: rules, newc: acc[:newc], exp: acc[:exp], totals: acc[:totals] }
        if manual? && !structural
          before = known[:mat] || {}
          plan[:changed] = acc[:mat].select { |u, name| before.key?(u) && before[u] != name }.map do |u, name|
            e, sp = acc[:info][u]
            { ent: e, id: e.entityID, sp: sp, have: name }
          end
        else
          plan[:fix] = take_tries(id, acc[:bad])
        end
        return nil if plan[:newc].empty? && Array(plan[:changed]).empty? && Array(plan[:fix]).empty?
        plan
      end

      # ---------- thực thi
      def self.rule_material(model, rule)
        return [nil, true] if rule['m'].nil?
        mat = model.materials[rule['m']]
        [mat, !mat.nil?]
      end

      def self.paint_chain(chain, material, opts, stats)
        target = chain.last
        return unless target && target.valid?
        Painter.clear_containers(chain[0...-1]) if material.nil?
        Painter.apply(target, material, opts, stats)
      end

      def self.apply_rule(model, anchor, rule, opts, stats)
        return if rule['k'] == 'skip'
        material, ok = rule_material(model, rule)
        return unless ok
        PathKey.resolve(anchor, rule['q']).each do |chain|
          t = chain.last
          next if rule['k'] == 'face' && !t.is_a?(Sketchup::Face)
          next if rule['k'] != 'face' && !container?(t)
          paint_chain(chain, material, opts, stats)
        end
      end

      # Đưa từng mặt / group bị lệch về đúng màu mong đợi (chỉ đúng chỗ lệch, không đổ lại cả tủ)
      def self.fix(model, entries, stats)
        entries.each do |b|
          e = b[:ent]
          next unless e.valid?
          mat = b[:want] ? model.materials[b[:want]] : nil
          next if b[:want] && mat.nil?
          e.material = mat
          if e.is_a?(Sketchup::Face)
            e.back_material = mat
            stats.faces += 1
          else
            stats.containers += 1
          end
        end
      end

      # Ghi nhớ những gì người dùng vừa đổ bằng Paint Bucket:
      #  - mặt: cả nhóm mặt của 1 luật đổi sang cùng 1 màu -> sửa màu của luật; còn lại -> luật từng mặt
      #  - group / tủ: luật cho group đó + đổ màu xuống các mặt bên trong (plugin tô thẳng lên mặt nên
      #    màu của group sẽ không hiện ra nếu không làm vậy)
      def self.learn_changes(model, plan, stats)
        anchor = plan[:anchor]
        rules = plan[:rules].map(&:dup)
        faces, conts = plan[:changed].partition { |c| c[:ent].is_a?(Sketchup::Face) }
        face_rules = []
        faces.group_by { |c| (w = plan[:exp][c[:id]]) ? w[1] : nil }.each do |k, list|
          names = list.map { |c| c[:have] }.uniq
          if k && names.size == 1 && list.size == plan[:totals][k]
            rules[k]['m'] = names.first
          else
            list.each { |c| face_rules << [c[:sp], c[:have]] }
          end
        end
        face_rules.first(MAX_LEARN).each { |sp, name| add_rule(rules, sp, 'face', name) }
        conts = conts.sort_by { |c| c[:sp].size }
        conts.each { |c| add_rule(rules, c[:sp], 'container', c[:have]) }
        save_rules(anchor, rules)
        add_history(anchor, plan[:changed].map { |c| c[:have] })
        opts = { unique: Settings.unique, own_only: true }
        conts.each do |c|
          material = c[:have] ? model.materials[c[:have]] : nil
          next if c[:have] && material.nil?
          PathKey.resolve(anchor, c[:sp]).each { |ch| paint_chain(ch, material, opts, stats) }
        end
        plan[:rules] = rules
      end

      def self.execute(model, plan, stats)
        anchor = plan[:anchor]
        if plan[:full] # khôi phục thủ công: đổ lại toàn bộ theo luật
          skip = plan[:rules].select { |r| r['k'] == 'skip' }.flat_map { |r| PathKey.resolve(anchor, r['q']).map(&:last) }
          opts = { unique: Settings.unique, skip: skip, own_only: true }
          plan[:rules].each { |r| apply_rule(model, anchor, r, opts, stats) }
          return
        end
        unless plan[:newc].empty?
          rules = plan[:rules].map(&:dup)
          plan[:newc].each { |sp| add_rule(rules, sp, 'skip', nil) }
          save_rules(anchor, rules)
          plan[:rules] = rules
        end
        learn_changes(model, plan, stats) unless Array(plan[:changed]).empty?
        fix(model, plan[:fix], stats) unless Array(plan[:fix]).empty?
      end

      def self.run_plans(model, plans, label, transparent)
        stats = Painter::Stats.new
        @busy = true
        model.start_operation(label, true, false, transparent)
        begin
          plans.each { |pl| execute(model, pl, stats) }
          model.commit_operation
        rescue StandardError
          model.abort_operation
          raise
        end
        plans.each { |pl| remember(pl[:anchor]) if pl[:anchor].valid? }
        stats
      ensure
        @busy = false
      end

      # ---------- lệnh thủ công: khôi phục màu cho đối tượng đang chọn (hoặc tất cả nếu không chọn)
      def self.restore_command(model)
        list = scan(model)
        sel = model.selection.to_a
        chosen = sel.empty? ? list : list.select { |a| sel.any? { |s| same?(s, a) } }
        plans = chosen.map do |a|
          rules = load_rules(a)
          rules.empty? ? nil : { anchor: a, full: true, rules: rules }
        end.compact
        if plans.empty?
          UI.messagebox('Chưa có màu (hoặc xóa màu) nào được ghi nhớ cho đối tượng đang chọn.' \
                        "\nHãy đổ màu bằng HP Hút & đổ màu trước.")
          return
        end
        plans.each { |pl| @stubborn.delete(pl[:anchor].entityID) }
        stats = run_plans(model, plans, 'HP Khôi phục màu', false)
        Sketchup.status_text = "Đã khôi phục màu: #{stats.faces} mặt, #{stats.containers} group/component"
      rescue StandardError => e
        UI.messagebox("#{PLUGIN_NAME} - Lỗi: #{e.message}")
      end

      # ---------- lệnh thủ công: xóa TOÀN BỘ màu của đối tượng đang chọn (không chọn = mọi tủ đã đổ)
      # Đưa mặt + group về màu mặc định (giữ màu chỉ dán cạnh) và ghi nhớ "xóa màu" để đổi kích
      # thước xong màu cũ không hiện lại.
      def self.erase_all_command(model)
        targets = model.selection.to_a.select { |e| container?(e) || e.is_a?(Sketchup::Face) }
        if targets.empty?
          targets = scan(model)
          if targets.empty?
            UI.messagebox('Hãy chọn tủ / group cần xóa toàn bộ màu.')
            return
          end
          ask = "Không có đối tượng nào đang chọn.\n" \
                "Xóa toàn bộ màu của #{targets.size} tủ / group đã đổ bằng Hp materials?"
          return unless UI.messagebox(ask, MB_YESNO) == IDYES
        end
        opts = { unique: Settings.unique }
        @busy = true
        stats = Painter.run(model, 'HP Xóa toàn bộ màu') do |st|
          targets.each { |t| erase_target(model, t, opts, st) if t.valid? }
        end
        Sketchup.status_text = Painter.summary(stats, :erase)
      rescue StandardError => e
        UI.messagebox("#{PLUGIN_NAME} - Lỗi: #{e.message}")
      ensure
        @busy = false
      end

      def self.erase_target(model, target, opts, stats)
        full = full_chain(model, [target])
        ai = anchor_index(full)
        seed = ai ? full[ai].material : nil
        old = materials_in(target)
        Painter.apply(target, nil, opts, stats)
        Painter.clear_containers(full[0...-1])
        after_paint(full, ai, container?(target) ? 'container' : 'face', nil, seed, old) if ai
      end
    end
  end
end

# encoding: UTF-8
module HP
  module Materials
    # "Khóa nhận diện" ổn định cho từng chi tiết, dùng thay cho chỉ số (index) trong entities.
    # One Click vẽ lại tủ khi đổi kích thước: entityID và thứ tự entities thay đổi, nhưng các
    # thuộc tính fuji_dict (sheet_id, node_id, section_id, origin của mặt...) được giữ nguyên.
    #
    # Mỗi bước trong đường dẫn = [khóa chính, khóa phụ, chỉ số]:
    #   - Group/Component: s:<sheet_id> | n:<node_id> | sec:<section_id> | sf:<section_face_id>
    #                      | c:<comp_type>#k | nm:<tên>#k | d:<definition>#k | i:<chỉ số>
    #     khóa phụ (chỉ dùng khi không tìm thấy khóa chính): t:<sheet_type>#k
    #   - Face: o:<origin_face|copy_face> (One Click) hoặc v:<pháp tuyến cục bộ>
    # Chỉ ĐỌC thuộc tính của One Click, không bao giờ ghi.
    module PathKey
      FUJI     = 'fuji_dict'.freeze
      ID_ATTRS = [%w[sheet_id s], %w[node_id n], %w[section_id sec], %w[section_face_id sf]].freeze

      def self.fuji(entity, key)
        entity.get_attribute(FUJI, key)
      rescue StandardError
        nil
      end

      def self.frame?(entity)
        Picker.container?(entity) && fuji(entity, 'comp_type') == 'FujiFrame'
      end

      PART_ATTRS = %w[sheet_id node_id section_id section_face_id comp_type].freeze

      def self.part?(e)
        Picker.container?(e) && PART_ATTRS.any? { |k| v = fuji(e, k); v && !v.to_s.empty? }
      end

      DEFAULT_LAYER_NAMES = ['', 'Layer0', 'Untagged'].freeze

      # Layer mặc định (Layer0 / "Untagged" từ SketchUp 2020, tên hiển thị khác theo ngôn ngữ):
      # nhận theo đúng đối tượng layer đầu tiên của model, không chỉ theo tên.
      def self.default_layer?(layer)
        return true if layer.nil?
        m = layer.model
        return true if m && m.layers.size > 0 && layer == m.layers[0]
        DEFAULT_LAYER_NAMES.include?(layer.name.to_s)
      rescue StandardError
        DEFAULT_LAYER_NAMES.include?(layer.name.to_s)
      end

      # Tên layer; layer mặc định luôn trả về '' để so sánh không phụ thuộc phiên bản / ngôn ngữ
      def self.layer_name(e)
        l = e.layer
        default_layer?(l) ? '' : l.name.to_s
      rescue StandardError
        ''
      end

      # Layer "thân" của 1 tấm: Layer0 + layer của mặt chính (origin_face / copy_face)
      def self.body_layers(parent)
        list = parent.definition.entities.to_a
        names = list.select { |f| f.is_a?(Sketchup::Face) && fuji(f, 'origin') }.map { |f| layer_name(f) }
        names << ''
        names.uniq
      end

      # Đối tượng có layer (tag) riêng do One Click / HP LINK gán bên trong tấm / khung One Click
      # (rãnh, rãnh LED, âm, lỗ, chốt...): giữ nguyên màu khi đổ / xóa cả tấm, cả tủ.
      #  - Chỉ áp dụng bên trong chi tiết One Click (parent có sheet_id / comp_type...); group thường thì không.
      #  - Tấm / khung One Click và mặt chính của tấm luôn được đổ, dù nằm trên layer nào.
      #  - Người dùng click thẳng vào đối tượng đó thì vẫn đổ / xóa được.
      #  - Component không phải chi tiết One Click (tay nắm, bản lề, ray, chân...) nằm trong tấm / khung
      #    One Click là phụ kiện: giữ nguyên vật liệu riêng của nó.
      def self.protected?(e, parent, body = nil)
        return false unless parent && part?(parent)
        return false if part?(e)
        return true if e.is_a?(Sketchup::ComponentInstance)
        name = layer_name(e)
        return false if name.empty? # layer mặc định
        return false if e.is_a?(Sketchup::Face) && fuji(e, 'origin')
        !(body || body_layers(parent)).include?(name)
      rescue StandardError
        false
      end

      # Mặt có dán cạnh (One Click / HP LINK ghi fuji_dict edge_banding + edge_color)
      def self.band_face?(face)
        v = fuji(face, 'edge_banding')
        v == true || v.to_s == 'true'
      end

      # Vật liệu màu chỉ dán cạnh (tên vật liệu = edge_color, vd. "#07f2f2"); nil nếu không tìm thấy
      def self.band_material(face)
        color = fuji(face, 'edge_color').to_s
        return nil if color.empty?
        mats = face.model.materials
        mats[color] || mats.find { |m| m.name.casecmp?(color) || m.display_name.casecmp?(color) }
      end

      def self.normal_key(face)
        n = face.normal
        format('v:%.3f,%.3f,%.3f', n.x, n.y, n.z).gsub('-0.000', '0.000')
      end

      def self.entities_list(container)
        container.definition.entities.to_a
      end

      # Khóa [chính, phụ] (chưa đánh số trùng) cho 1 entity
      def self.raw_key(e, idx)
        if e.is_a?(Sketchup::Face)
          origin = fuji(e, 'origin')
          return origin ? ["o:#{origin}", normal_key(e), false] : [normal_key(e), nil, false]
        end
        ID_ATTRS.each do |attr, tag|
          v = fuji(e, attr)
          next if v.nil? || v.to_s.empty?
          st = fuji(e, 'sheet_type')
          return ["#{tag}:#{v}", st ? "t:#{st}" : nil, false]
        end
        ct = fuji(e, 'comp_type')
        return ["c:#{ct}", nil, true] if ct
        name = e.name.to_s
        return ["nm:#{name}", nil, true] unless name.empty?
        # Bỏ đuôi "#25" do Make Unique thêm vào, để tên không đổi sau mỗi lần Make Unique
        return ["d:#{e.definition.name.to_s.sub(/#\d+\z/, '')}", nil, true] if e.is_a?(Sketchup::ComponentInstance)
        ["i:#{idx}", nil, false]
      end

      # Vị trí để xếp thứ tự các chi tiết trùng khóa (dưới -> trên, trái -> phải, trước -> sau).
      # Ổn định khi One Click vẽ lại / đổi thứ tự lưu, khác với chỉ số trong entities.
      def self.pos_key(e)
        c = e.bounds.center
        [(c.z.to_f * 10).round, (c.x.to_f * 10).round, (c.y.to_f * 10).round]
      rescue StandardError
        [0, 0, 0]
      end

      # Thứ hạng (1, 2, ...) của mỗi phần tử trong nhóm cùng khóa, xếp theo vị trí
      def self.ranks(list, keys)
        groups = Hash.new { |h, k| h[k] = [] }
        keys.each_with_index { |k, i| groups[k] << i if k }
        rank = {}
        groups.each_value do |idxs|
          sorted = idxs.size == 1 ? idxs : idxs.sort_by { |i| pos_key(list[i]) + [i] }
          sorted.each_with_index { |i, r| rank[i] = r + 1 }
        end
        rank
      end

      # Bước khóa cho mọi phần tử của 1 danh sách entities (nil nếu không phải face/group/component).
      # Group/component trùng khóa (vd. tấm copy mang cùng sheet_id) được đánh số theo vị trí:
      # tấm đầu giữ khóa gốc, các tấm sau thêm "@2", "@3"...
      def self.steps_of(list)
        raws = list.each_with_index.map do |e, i|
          e.is_a?(Sketchup::Face) || Picker.container?(e) ? raw_key(e, i) : nil
        end
        cont = list.map { |e| Picker.container?(e) }
        main_rank = ranks(list, raws.each_with_index.map { |r, i| r && cont[i] ? r[0] : nil })
        alt_rank = ranks(list, raws.each_with_index.map { |r, i| r && cont[i] ? r[1] : nil })
        raws.each_with_index.map do |r, i|
          next nil unless r
          main, alt, counted = r
          if cont[i]
            k = main_rank[i]
            main = counted ? "#{main}##{k}" : (k > 1 ? "#{main}@#{k}" : main)
            alt = "#{alt}##{alt_rank[i]}" if alt
          end
          [main, alt, i]
        end
      end

      def self.step_of(parent, child)
        list = entities_list(parent)
        i = list.index { |e| e.equal?(child) || e.entityID == child.entityID }
        i ? steps_of(list)[i] : nil
      end

      # Dò đường dẫn [anchor, ..., target] trong cây con của anchor (theo entityID); nil nếu không thấy
      def self.find_chain(anchor, target, depth = 0)
        return [anchor] if anchor.entityID == target.entityID
        return nil if depth > 20 || !Picker.container?(anchor)
        entities_list(anchor).each do |e|
          if e.entityID == target.entityID
            return [anchor, e]
          elsif Picker.container?(e)
            sub = find_chain(e, target, depth + 1)
            return [anchor] + sub if sub
          end
        end
        nil
      rescue StandardError
        nil
      end

      # chain = [anchor, ..., đích] -> mảng bước khóa (nil nếu chuỗi bị đứt)
      def self.steps_for_chain(chain)
        out = []
        chain.each_cons(2) do |parent, child|
          st = step_of(parent, child)
          return nil unless st
          out << st
        end
        out
      end

      def self.join(steps)
        steps.map(&:first).join('/')
      end

      # So khớp 1 bước của luật với 1 bước của chi tiết (theo khóa chính, hoặc chỉ số với luật cũ)
      def self.step_eq?(rule_step, node_step)
        return true if rule_step[0] == node_step[0]
        rule_step[0].start_with?('i:') && rule_step[2] == node_step[2]
      end

      def self.prefix?(short, long)
        return false if short.size > long.size
        short.each_with_index.all? { |s, i| step_eq?(s, long[i]) }
      end

      # Cùng 1 đích. Mặt nhận diện theo pháp tuyến (v:) phải trùng cả chỉ số, vì trong 1 group
      # thường có nhiều mặt cùng hướng.
      def self.same_target?(a, b)
        return false unless a.size == b.size && prefix?(a, b)
        a.empty? || !a.last[0].start_with?('v:') || a.last[2] == b.last[2]
      end

      # Tìm các entity con của parent khớp với step. Face có thể trả về nhiều mặt cùng khóa
      # (vd. mặt bị chia bởi rãnh / lỗ), Group/Component chỉ trả về 1.
      def self.resolve_step(parent, step, cache = nil)
        return [] unless Picker.container?(parent) && parent.valid?
        list, steps = listing(parent, cache)
        main, alt, idx = step
        if idx && steps[idx] && (steps[idx][0] == main || main.start_with?('i:'))
          return [list[idx]]
        end
        hits = pick(list, steps, 0, main)
        hits = pick(list, steps, 1, alt) if hits.empty? && alt
        hits
      end

      def self.pick(list, steps, slot, key)
        idx = []
        steps.each_with_index { |s, i| idx << i if s && s[slot] == key }
        return [] if idx.empty?
        return [list[idx.first]] unless list[idx.first].is_a?(Sketchup::Face)
        idx.map { |i| list[i] }
      end

      def self.listing(parent, cache)
        return build_listing(parent) unless cache
        cache[parent.definition] ||= build_listing(parent)
      end

      def self.build_listing(parent)
        list = entities_list(parent)
        [list, steps_of(list)]
      end

      # -> mảng chuỗi [anchor, ..., đích] cho mọi đích khớp với đường dẫn khóa
      def self.resolve(anchor, steps, cache = nil)
        chains = [[anchor]]
        steps.each do |st|
          chains = chains.flat_map do |ch|
            resolve_step(ch.last, st, cache).map { |e| ch + [e] }
          end
          return [] if chains.empty?
        end
        chains
      end

      # Chuyển đường dẫn chỉ số (luật của bản <= 1.7) sang đường dẫn khóa theo cấu trúc hiện tại
      def self.from_indices(anchor, path)
        node = anchor
        out = []
        path.each do |i|
          if node && Picker.container?(node)
            list = entities_list(node)
            st = list[i] ? steps_of(list)[i] : nil
            if st
              out << st
              node = list[i]
              next
            end
          end
          node = nil
          out << ["i:#{i}", nil, i]
        end
        out
      end
    end
  end
end

# encoding: UTF-8
module HP
  module Materials
    # Chẩn đoán trạng thái màu của đối tượng đang chọn (chạy trước và sau khi chỉnh kích thước
    # để biết màu bị mất ở đâu).
    module Diagnostic
      def self.mat_name(material)
        material ? material.display_name : 'nil (mặc định)'
      end

      def self.scan(entities, depth, acc)
        acc[:max_depth] = depth if depth > acc[:max_depth]
        entities.each do |e|
          if e.is_a?(Sketchup::Face)
            acc[:faces] += 1
            acc[:front_nil] += 1 if e.material.nil?
            acc[:back_nil] += 1 if e.back_material.nil?
            name = mat_name(e.material)
            acc[:front][name] = acc[:front].fetch(name, 0) + 1
          elsif Picker.container?(e)
            acc[:containers] += 1
            acc[:container_nil] += 1 if e.material.nil?
            acc[:dc] += 1 if e.attribute_dictionary('dynamic_attributes')
            sub = e.is_a?(Sketchup::Group) ? e.entities : e.definition.entities
            scan(sub, depth + 1, acc)
          end
        end
      end

      def self.report
        model = Sketchup.active_model
        sel = model.selection.to_a.select { |e| Picker.container?(e) || e.is_a?(Sketchup::Face) }
        return 'Hãy chọn một group/component (hoặc face) rồi chạy lại.' if sel.empty?

        lines = []
        lines << "Hp materials v#{VERSION} | SketchUp #{Sketchup.version}"
        sel.first(3).each do |e|
          lines << '------------------------------'
          lines << "Loại: #{e.class.name.split('::').last}"
          if Picker.container?(e)
            defn = e.definition
            lines << "Tên: #{e.name.to_s.empty? ? '(không tên)' : e.name} | Definition: #{defn.name}"
            lines << "Số bản dùng chung definition: #{defn.count_used_instances}"
            lines << "Vật liệu của chính đối tượng: #{mat_name(e.material)}"
            lines << "Tủ One Click (FujiFrame): #{PathKey.frame?(e) ? 'CÓ' : 'không'}"
            rules = Keeper.load_rules(e)
            lines << "Luật màu Hp materials đã ghi nhớ: #{rules.size}"
            unless rules.empty?
              bad = Keeper.analyze(Sketchup.active_model, e, rules, nil)[:bad]
              lines << "Số chỗ đang lệch so với màu đã nhớ: #{bad.size}"
              bad.first(5).each do |b|
                lines << "  #{PathKey.join(b[:sp])}: đang #{b[:have] || 'mặc định'}, nhớ #{b[:want] || 'mặc định'}"
              end
            end
            hist = Keeper.history(e, rules)
            lines << "Vật liệu đã từng đổ: #{hist.empty? ? '(chưa có)' : hist.last(8).join(', ')}"
            rules.last(8).each do |r|
              where = r['q'].empty? ? '(cả tủ / group)' : PathKey.join(r['q'])
              what = r['k'] == 'skip' ? 'bỏ qua (trả cho One Click)' : (r['m'] || 'xóa màu')
              lines << "  #{r['k']} #{where} = #{what}"
            end
            dc = e.attribute_dictionary('dynamic_attributes') || defn.attribute_dictionary('dynamic_attributes')
            lines << "Dynamic Component: #{dc ? 'CÓ' : 'không'}"
            if dc
              %w[material _material_formula lenx leny lenz].each do |k|
                lines << "  dc.#{k} = #{dc[k].inspect}" unless dc[k].nil?
              end
            end
            acc = { faces: 0, front_nil: 0, back_nil: 0, front: {}, containers: 0, container_nil: 0,
                    dc: 0, max_depth: 0 }
            scan(e.is_a?(Sketchup::Group) ? e.entities : defn.entities, 1, acc)
            lines << "Số cấp lồng: #{acc[:max_depth]} | group/component bên trong: #{acc[:containers]} " \
                     "(chưa có vật liệu: #{acc[:container_nil]}, là Dynamic Component: #{acc[:dc]})"
            lines << "Số face: #{acc[:faces]} | mặt trước chưa có vật liệu: #{acc[:front_nil]} | " \
                     "mặt sau chưa có vật liệu: #{acc[:back_nil]}"
            acc[:front].sort_by { |_, v| -v }.first(6).each { |n, v| lines << "  mặt trước = #{n}: #{v} face" }
          else
            lines << "Mặt trước: #{mat_name(e.material)} | Mặt sau: #{mat_name(e.back_material)}"
          end
        end
        lines.join("\n")
      end

      def self.run
        text = report
        puts text
        UI.messagebox(text, MB_MULTILINE) rescue UI.messagebox(text)
      end
    end
  end
end

# encoding: UTF-8
module HP
  module Materials
    # Hút vật liệu từ mặt dưới con trỏ (dùng chung cho công cụ Hút màu và Alt+click khi đổ màu)
    module Sampler
      # Vật liệu đã hút được plugin tự nhớ. KHÔNG dựa vào materials.current của SketchUp vì
      # SketchUp có thể tự đổi giá trị này (khi chọn đối tượng, đổi công cụ, bảng Materials...)
      # khiến màu đổ bị quay về màu cũ. Nhớ cả đối tượng (đổi tên vật liệu vẫn đúng) lẫn tên.
      @picked = nil
      @picked_name = nil

      def self.picked_material(model = Sketchup.active_model)
        m = @picked
        return m if m && m.valid? && m.model == model
        m = @picked_name ? model.materials[@picked_name] : nil
        m || model.materials.current
      rescue StandardError
        model.materials.current
      end

      # Vật liệu hiệu lực của mặt đang nhìn thấy: vật liệu của mặt (mặt trước/sau theo góc nhìn);
      # nếu mặt để mặc định thì lấy vật liệu của group/component gần nhất bao ngoài
      # (áp dụng cho cả group của One Click lẫn group thường).
      def self.sample_at(view, x, y)
        hit = Picker.pick(view, x, y)
        return nil unless hit && hit[:path].last.is_a?(Sketchup::Face)

        path = hit[:path]
        face = path.last
        containers = path.select { |e| Picker.container?(e) }
        model = Sketchup.active_model
        tr = hit[:tr]

        back = face.normal.transform(tr).dot(view.camera.direction) > 0
        material = back ? face.back_material : face.material
        material ||= containers.reverse.map(&:material).compact.first

        if material
          color = material.color
          name = material.display_name
          textured = !material.texture.nil?
        else
          color = model.rendering_options[back ? 'FaceBackColor' : 'FaceFrontColor']
          name = back ? 'Mặc định (mặt sau)' : 'Mặc định (mặt trước)'
          textured = false
        end

        hex = format('#%02X%02X%02X', color.red, color.green, color.blue)
        label = "#{name} #{hex}"
        label += ' (texture)' if textured
        { face: face, tr: tr, color: color, hex: hex, name: name, label: label, material: material }
      end

      # Đặt vật liệu đã hút làm vật liệu hiện tại (dùng cho Đổ màu)
      def self.take(info)
        model = Sketchup.active_model
        material = info[:material] || color_material(model, info[:color])
        @picked = material
        @picked_name = material.name
        model.materials.current = material
        material
      end

      # Mặt chưa có vật liệu (màu mặc định): tạo vật liệu trơn cùng màu
      def self.color_material(model, color)
        name = format('HP_%02X%02X%02X', color.red, color.green, color.blue)
        material = model.materials[name]
        unless material
          material = model.materials.add(name)
          material.color = color
        end
        material
      end
    end
  end
end

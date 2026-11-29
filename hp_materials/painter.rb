# encoding: UTF-8
module HP
  module Materials
    # Lõi đổ màu / xóa màu. Vật liệu được gán TRỰC TIẾP lên mặt trước + mặt sau của từng
    # Face (đệ quy qua mọi cấp group/component lồng nhau) và lên chính group/component,
    # nên khi di chuyển, scale, push/pull... màu vẫn giữ nguyên.
    # Chỉ thay đổi vật liệu - không đụng tới tag/layer, tên, cạnh hay thuộc tính (fuji_dict) của One Click.
    module Painter
      class Stats
        attr_accessor :faces, :containers, :skipped

        def initialize
          @faces = 0
          @containers = 0
          @skipped = 0
        end
      end

      def self.entities_of(instance)
        instance.is_a?(Sketchup::Group) ? instance.entities : instance.definition.entities
      end

      def self.shared?(instance)
        instance.definition.count_used_instances > 1
      rescue StandardError
        false
      end

      # Group luôn được làm unique; Component chỉ làm unique khi người dùng bật tùy chọn.
      def self.unique_allowed?(instance, opts)
        instance.respond_to?(:make_unique) && (instance.is_a?(Sketchup::Group) || opts[:unique])
      end

      def self.make_unique_if_needed(instance, opts)
        return unless shared?(instance) && unique_allowed?(instance, opts)
        instance.make_unique
      end

      def self.locked?(entity)
        entity.respond_to?(:locked?) && entity.locked?
      end

      # Đối tượng KHÔNG được đổ khi đi xuống từ cấp trên (parent != nil). Dùng chung cho apply và
      # visit để phần kiểm tra màu (Keeper) và phần đổ màu luôn khớp nhau tuyệt đối.
      def self.skip?(entity, opts, parent, body)
        return true if opts[:skip] && opts[:skip].any? { |x| Keeper.same?(x, entity) } # đã trả cho One Click
        return false unless parent # đối tượng người dùng click / luật nhắm thẳng tới: luôn đổ
        return true if PathKey.protected?(entity, parent, body) # layer riêng / phụ kiện của One Click
        # Plugin tự đổ lại: không lan sang tủ khác / đối tượng có ghi nhớ riêng nằm bên trong
        opts[:own_only] && Keeper.independent?(nil, entity)
      end

      # Duyệt (chỉ đọc) đúng các mặt / group mà apply sẽ gán vật liệu (không gồm mặt dán cạnh)
      def self.visit(entity, opts, parent = nil, body = nil, depth = 0, &blk)
        return if depth > 30 || skip?(entity, opts, parent, body)
        if entity.is_a?(Sketchup::Face)
          yield entity unless PathKey.band_face?(entity)
        elsif Picker.container?(entity) && !locked?(entity)
          yield entity
          b = PathKey.body_layers(entity)
          entity.definition.entities.to_a.each { |c| visit(c, opts, entity, b, depth + 1, &blk) }
        end
      end

      # material = nil  => xóa màu
      # parent = nil: đối tượng người dùng click / luật nhắm thẳng tới (luôn đổ);
      # các cấp con (parent != nil) có layer riêng của One Click được giữ nguyên màu
      def self.apply(entity, material, opts, stats, parent = nil, body = nil)
        return if skip?(entity, opts, parent, body)
        if entity.is_a?(Sketchup::Face)
          if PathKey.band_face?(entity)
            keep_band(entity) # mặt dán cạnh giữ màu chỉ, không đổ / xóa
          else
            entity.material = material
            entity.back_material = material
            stats.faces += 1
          end
        elsif Picker.container?(entity)
          if locked?(entity)
            stats.skipped += 1
          else
            make_unique_if_needed(entity, opts)
            entity.material = material
            stats.containers += 1
            body = PathKey.body_layers(entity)
            entities_of(entity).to_a.each { |child| apply(child, material, opts, stats, entity, body) }
          end
        end
      end

      # Trả lại màu chỉ cho mặt dán cạnh (bản 1.8.0 đã lỡ đổ đè lên)
      def self.keep_band(face)
        band = PathKey.band_material(face)
        return unless band
        face.material = band unless face.material == band
        face.back_material = band if face.back_material && face.back_material != band
      end

      # Xóa vật liệu các group bao ngoài để mặt vừa xóa màu không thừa hưởng màu cũ của cấp trên
      def self.clear_containers(list)
        list.each do |c|
          next unless Picker.container?(c) && c.valid?
          next if locked?(c)
          c.material = nil if c.material
        end
      end

      # Tách các group/component dùng chung trên đường dẫn [ngoài, ..., đích] trước khi đổ màu,
      # để đổ 1 tủ (bản copy) không làm đổi màu các bản copy khác. from = vị trí bắt đầu được phép
      # make unique (bỏ qua các group đang mở để chỉnh sửa). Trả về đường dẫn mới.
      def self.isolate(chain, from, opts)
        result = chain.dup
        (from...(result.size - 1)).each do |i|
          c = result[i]
          next unless Picker.container?(c)
          next unless shared?(c) && unique_allowed?(c, opts)
          old_child = result[i + 1]
          step = PathKey.step_of(c, old_child)
          center = old_child.bounds.center
          c.make_unique
          hits = step ? PathKey.resolve_step(c, step) : []
          raise 'không tìm lại được chi tiết sau khi Make Unique' if hits.empty?
          result[i + 1] = hits.min_by { |h| h.bounds.center.distance(center) }
        end
        result
      end

      # Toàn bộ thao tác nằm trong 1 undo duy nhất. Khối (block) nhận stats và làm việc đổ màu.
      def self.run(model, label)
        stats = Stats.new
        model.start_operation(label, true)
        begin
          yield stats
          model.commit_operation
        rescue StandardError
          model.abort_operation
          raise
        end
        stats
      end

      def self.summary(stats, action)
        verb = action == :paint ? 'Đã đổ màu' : 'Đã xóa màu'
        text = "#{verb}: #{stats.faces} mặt (face), #{stats.containers} group/component"
        text += " | bỏ qua #{stats.skipped} đối tượng bị khóa" if stats.skipped > 0
        text
      end
    end
  end
end

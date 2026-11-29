# encoding: UTF-8
module HP
  module Materials
    # Tìm mặt dưới con trỏ (xuyên qua mọi cấp group) và trả về path [instance..., face]
    module Picker
      def self.container?(entity)
        entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
      end

      # -> { path: [instance..., face], tr: transformation của mặt ra tọa độ thế giới } hoặc nil
      def self.pick(view, x, y)
        ph = view.pick_helper
        ph.do_pick(x, y)
        face = ph.picked_face
        return nil unless face

        ph.count.times do |i|
          leaf = ph.leaf_at(i)
          next unless leaf.is_a?(Sketchup::Face) && leaf.entityID == face.entityID
          path = ph.path_at(i)
          next if path.nil? || path.empty?
          return { path: path, tr: ph.transformation_at(i) }
        end
        nil
      end

      def self.path_at(view, x, y)
        hit = pick(view, x, y)
        hit ? hit[:path] : nil
      end

      # Transformation của containers[idx] (ra tọa độ thế giới) suy ngược từ transformation của mặt
      def self.container_transform(leaf_tr, containers, idx)
        inner = containers[(idx + 1)..-1].inject(Geom::Transformation.new) { |t, e| t * e.transformation }
        leaf_tr * inner.inverse
      end
    end
  end
end

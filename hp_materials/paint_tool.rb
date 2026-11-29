# encoding: UTF-8
module HP
  module Materials
    # Công cụ đổ màu / xóa màu bằng chuột, xuyên mọi cấp group lồng nhau.
    # Phạm vi (menu Extensions > Hp materials hoặc nhấn Tab khi đang dùng công cụ):
    #   :face  - từng chi tiết (một mặt)
    #   :inner - group/component con gần nhất chứa mặt đang trỏ
    #   :outer - group/component ngoài cùng
    # Đổ màu dùng vật liệu vừa hút (do plugin tự nhớ). Alt+click để hút lại ngay trong lúc đổ.
    class PaintTool
      VK_TAB      = 9
      PAINT_COLOR = Sketchup::Color.new(0, 120, 255)
      ERASE_COLOR = Sketchup::Color.new(255, 60, 60)
      MODE_LABELS = {
        face:  'Từng chi tiết (face)',
        inner: 'Group/Component con gần nhất',
        outer: 'Group/Component ngoài cùng'
      }.freeze
      BOX_EDGES = [[0, 1], [1, 3], [3, 2], [2, 0],
                   [4, 5], [5, 7], [7, 6], [6, 4],
                   [0, 4], [1, 5], [2, 6], [3, 7]].freeze

      def initialize(action)
        @action = action # :paint hoặc :erase
        @target = nil
      end

      def activate
        update_status
        Sketchup.active_model.active_view.invalidate
      end

      def deactivate(view)
        Sketchup.status_text = ''
        view.invalidate
      end

      def resume(view)
        update_status
        view.invalidate
      end

      def onCancel(_reason, view)
        @target = nil
        view.invalidate
      end

      def onMouseMove(_flags, x, y, view)
        @target = pick_target(view, x, y)
        view.invalidate
      end

      def onLButtonDown(flags, x, y, view)
        if @action == :paint && (flags & ALT_MODIFIER_MASK) != 0
          info = Sampler.sample_at(view, x, y)
          if info
            Sampler.take(info)
            update_status
          end
          return
        end
        @target = pick_target(view, x, y)
        apply_target(view)
      end

      def onKeyDown(key, _repeat, _flags, view)
        return unless key == VK_TAB
        modes = Settings::MODES
        Settings.mode = modes[(modes.index(Settings.mode) + 1) % modes.size]
        @target = nil
        update_status
        view.invalidate
      end

      def draw(view)
        return unless @target
        view.line_width = 3
        view.line_stipple = ''
        view.drawing_color = @action == :paint ? PAINT_COLOR : ERASE_COLOR
        if @target[:kind] == :face
          pts = @target[:entity].outer_loop.vertices.map { |v| v.position.transform(@target[:tr]) }
          view.draw(GL_LINE_LOOP, pts) if pts.size > 2
        else
          draw_box(view)
        end
      rescue StandardError
        nil
      end

      private

      def draw_box(view)
        bb = @target[:entity].definition.bounds
        return if bb.empty?
        corners = (0..7).map { |i| bb.corner(i).transform(@target[:tr]) }
        pts = []
        BOX_EDGES.each { |a, b| pts << corners[a] << corners[b] }
        view.draw(GL_LINES, pts)
      end

      def update_status
        mode = MODE_LABELS[Settings.mode]
        if @action == :paint
          current = Sampler.picked_material
          name = current ? current.display_name : '(chưa có - hãy dùng HP Hút màu)'
          Sketchup.status_text =
            "HP Đổ màu | Vật liệu: #{name} | Phạm vi: #{mode} | Click: đổ | Tab: đổi phạm vi | Alt+click: hút màu"
        else
          Sketchup.status_text = "HP Xóa màu | Phạm vi: #{mode} | Click: xóa màu | Tab: đổi phạm vi"
        end
      end

      def pick_target(view, x, y)
        hit = Picker.pick(view, x, y)
        return nil unless hit
        build_target(hit[:path], hit[:tr])
      end

      def build_target(path, leaf_tr)
        face = path.last
        return nil unless face.is_a?(Sketchup::Face)

        containers = path.select { |e| Picker.container?(e) }
        mode = Settings.mode
        # Các group đang mở để sửa (đã "vào trong"): không phải đích để đổ
        open = (Sketchup.active_model.active_path || []).to_a
        first = containers.index { |c| open.none? { |o| Keeper.same?(o, c) } }

        if mode == :face || first.nil?
          return { entity: face, tr: leaf_tr, kind: :face, chain: containers + [face] }
        end

        # "Ngoài cùng" = group ngoài cùng TRONG group đang mở (vào trong group tổng rồi thì đổ được
        # riêng từng group con của nó)
        idx = mode == :outer ? first : containers.size - 1
        { entity: containers[idx], tr: Picker.container_transform(leaf_tr, containers, idx),
          kind: :container, chain: containers[0..idx] }
      end

      def apply_target(view)
        return unless @target
        model = Sketchup.active_model
        material = nil
        if @action == :paint
          material = Sampler.picked_material(model)
          unless material
            Sketchup.status_text = 'HP Đổ màu: chưa có vật liệu - hãy dùng HP Hút màu trước'
            return
          end
        end
        label = @action == :paint ? 'HP Đổ màu' : 'HP Xóa màu'
        kind = @target[:kind]
        full = Keeper.full_chain(model, @target[:chain])
        open = (model.active_path || []).size
        ai = Keeper.anchor_index(full)
        seed = ai ? full[ai].material : nil # màu tủ trước khi đổ / xóa
        old = ai ? Keeper.materials_in(@target[:entity]) : [] # vật liệu sắp bị đổ đè / xóa
        opts = { unique: Settings.unique }

        stats = Painter.run(model, label) do |st|
          chain = Painter.isolate(full, open, opts) # tách bản copy dùng chung trước khi đổ
          target = chain.last
          Painter.apply(target, material, opts, st)
          # Xóa màu: bỏ luôn vật liệu của các group bao ngoài, nếu không mặt vừa xóa sẽ thừa hưởng
          # lại màu cũ của group cha (không phải màu mặc định)
          Painter.clear_containers(chain[0...-1]) if material.nil?
          Keeper.after_paint(chain, ai, kind, material, seed, old) if ai
        end
        Sketchup.status_text = Painter.summary(stats, @action)
        view.invalidate
      rescue StandardError => e
        UI.messagebox("#{PLUGIN_NAME} - Lỗi: #{e.message}")
      end
    end
  end
end

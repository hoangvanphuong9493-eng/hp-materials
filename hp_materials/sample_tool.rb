# encoding: UTF-8
module HP
  module Materials
    # Công cụ hút màu: click vào mặt (kể cả trong group lồng nhiều cấp) để lấy đúng vật liệu
    # (kể cả texture) đang hiển thị, rồi chuyển sang công cụ Đổ màu của Hp materials.
    class SampleTool
      HIGHLIGHT = Sketchup::Color.new(255, 190, 0)
      IDLE_TEXT = 'HP Hút & đổ màu | Click vào một mặt để lấy vật liệu, sau đó click để đổ'.freeze

      def initialize
        @info = nil
      end

      def activate
        Sketchup.status_text = IDLE_TEXT
        Sketchup.active_model.active_view.invalidate
      end

      def deactivate(view)
        Sketchup.status_text = ''
        view.invalidate
      end

      def resume(view)
        activate
        view.invalidate
      end

      def onCancel(_reason, view)
        @info = nil
        view.invalidate
      end

      def onMouseMove(_flags, x, y, view)
        @info = Sampler.sample_at(view, x, y)
        Sketchup.status_text = @info ? "HP Hút & đổ màu | #{@info[:label]} | Click để lấy rồi đổ" : IDLE_TEXT
        view.invalidate
      end

      def onLButtonDown(_flags, x, y, view)
        @info = Sampler.sample_at(view, x, y)
        return unless @info
        Sampler.take(@info)
        Commands.start_paint
      end

      def draw(view)
        return unless @info
        view.line_width = 3
        view.line_stipple = ''
        view.drawing_color = HIGHLIGHT
        pts = @info[:face].outer_loop.vertices.map { |v| v.position.transform(@info[:tr]) }
        view.draw(GL_LINE_LOOP, pts) if pts.size > 2
      rescue StandardError
        nil
      end
    end
  end
end

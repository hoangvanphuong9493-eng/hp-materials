# encoding: UTF-8
require 'sketchup.rb'

require_relative 'settings'
require_relative 'picker'
require_relative 'path_key'
require_relative 'painter'
require_relative 'keeper'
require_relative 'sampler'
require_relative 'sample_tool'
require_relative 'paint_tool'
require_relative 'diagnostic'

module HP
  module Materials
    ICON_DIR = File.join(__dir__, 'icons').freeze

    module Commands
      def self.start_sample
        Sketchup.active_model.select_tool(SampleTool.new)
      end

      def self.start_paint
        Sketchup.active_model.select_tool(PaintTool.new(:paint))
      end

      def self.start_erase
        Sketchup.active_model.select_tool(PaintTool.new(:erase))
      end

      def self.restore_colors
        Keeper.restore_command(Sketchup.active_model)
      end

      def self.erase_all
        Keeper.erase_all_command(Sketchup.active_model)
      end

      def self.show_console
        if defined?(SKETCHUP_CONSOLE)
          SKETCHUP_CONSOLE.show
        else
          Sketchup.send_action('showRubyPanel:')
        end
      end

      def self.about
        UI.messagebox("#{PLUGIN_NAME}\nPhiên bản #{VERSION}\n\n" \
                      "Hút vật liệu (kể cả texture), đổ màu và xóa màu từng chi tiết hoặc cả group\n" \
                      "(kể cả group lồng nhiều cấp).")
      end

      def self.icon(name, size = 24)
        png = File.join(ICON_DIR, "#{name}_#{size}.png")
        return png if File.exist?(png)
        File.join(ICON_DIR, "#{name}.svg")
      end

      def self.make_command(title, tip, icon_name, &block)
        cmd = UI::Command.new(title, &block)
        cmd.tooltip = tip
        cmd.status_bar_text = tip
        cmd.small_icon = icon(icon_name, 16)
        cmd.large_icon = icon(icon_name, 24)
        cmd
      end
    end

    unless file_loaded?(__FILE__)
      begin
        # Hút màu xong tự chuyển sang đổ màu (không cần nút Đổ màu riêng)
        cmd_pick = Commands.make_command(
          'HP Hút & đổ màu', 'HP Hút & đổ màu - click lấy vật liệu (kể cả texture), sau đó click để đổ ' \
                             'lên chi tiết / group (Tab: đổi phạm vi, Alt+click: hút màu khác)', 'pick'
        ) { Commands.start_sample }
        cmd_erase = Commands.make_command(
          'HP Xóa màu', 'HP Xóa màu - xóa màu từng chi tiết hoặc cả group (Tab: đổi phạm vi)', 'erase'
        ) { Commands.start_erase }

        cmd_erase_all = Commands.make_command(
          'HP Xóa toàn bộ màu', 'HP Xóa toàn bộ màu - đưa tủ / group đang chọn về màu mặc định ' \
                                '(giữ màu chỉ dán cạnh và các layer riêng của One Click; không chọn gì = mọi tủ đã đổ màu)', 'erase'
        ) { Commands.erase_all }

        cmd_restore = Commands.make_command(
          'HP Khôi phục màu', 'HP Khôi phục màu - đổ lại màu đã đổ (sau khi plugin khác đặt lại vật liệu)', 'restore'
        ) { Commands.restore_colors }

        toolbar = UI::Toolbar.new('Hp materials')
        [cmd_pick, cmd_erase, cmd_erase_all, cmd_restore].each { |c| toolbar.add_item(c) }
        # restore() KHÔNG hiện toolbar mới lần đầu (trạng thái NEVER_SHOWN) -> phải show()
        if toolbar.get_last_state == TB_NEVER_SHOWN
          toolbar.show
        else
          toolbar.restore
        end

        menu = UI.menu('Extensions').add_submenu('Hp materials')
        [cmd_pick, cmd_erase, cmd_erase_all, cmd_restore].each { |c| menu.add_item(c) }
        menu.add_separator

        scope = menu.add_submenu('Phạm vi đổ / xóa (Tab)')
        PaintTool::MODE_LABELS.each do |mode, label|
          cmd = UI::Command.new(label) { Settings.mode = mode }
          cmd.set_validation_proc { Settings.mode == mode ? MF_CHECKED : MF_UNCHECKED }
          scope.add_item(cmd)
        end

        cmd_unique = UI::Command.new('Component dùng chung: tự Make Unique') { Settings.unique = !Settings.unique }
        cmd_unique.set_validation_proc { Settings.unique ? MF_CHECKED : MF_UNCHECKED }
        menu.add_item(cmd_unique)

        cmd_keep = UI::Command.new('Tự động giữ màu khi chỉnh sửa / đổi kích thước') { Settings.keep = !Settings.keep }
        cmd_keep.set_validation_proc { Settings.keep ? MF_CHECKED : MF_UNCHECKED }
        menu.add_item(cmd_keep)

        menu.add_separator
        menu.add_item('Chẩn đoán màu (đối tượng đang chọn)') { Diagnostic.run }
        menu.add_item('Ruby Console') { Commands.show_console }
        menu.add_item("Giới thiệu (v#{VERSION})") { Commands.about }

        Sketchup.add_observer(Keeper::AppWatcher.new)
        Keeper.attach(Sketchup.active_model)

        file_loaded(__FILE__)
      rescue StandardError, ScriptError => e
        puts "[#{PLUGIN_NAME}] Loi khoi tao toolbar/menu: #{e.class}: #{e.message}"
        puts e.backtrace.first(6).join("\n")
      end
    end
  end
end

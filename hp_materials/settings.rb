# encoding: UTF-8
module HP
  module Materials
    # Lưu cấu hình (phạm vi đổ/xóa, make unique) giữa các lần mở SketchUp
    module Settings
      SECTION = 'HP_Materials'.freeze
      MODES   = %i[face inner outer].freeze

      def self.mode
        m = Sketchup.read_default(SECTION, 'mode', 'face').to_s.to_sym
        MODES.include?(m) ? m : :face
      end

      def self.mode=(value)
        m = value.to_s.to_sym
        Sketchup.write_default(SECTION, 'mode', m.to_s) if MODES.include?(m)
      end

      def self.unique
        v = Sketchup.read_default(SECTION, 'unique', true)
        v == true || v.to_s == 'true'
      end

      # Tự động giữ màu khi plugin khác vẽ lại / đặt lại vật liệu (vd. One Click đổi kích thước)
      def self.keep
        v = Sketchup.read_default(SECTION, 'keep', true)
        v == true || v.to_s == 'true'
      end

      def self.keep=(value)
        Sketchup.write_default(SECTION, 'keep', value ? true : false)
      end

      def self.unique=(value)
        Sketchup.write_default(SECTION, 'unique', value ? true : false)
      end
    end
  end
end

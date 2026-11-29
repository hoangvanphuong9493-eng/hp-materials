# encoding: UTF-8
# Hp materials - loader (đăng ký extension với SketchUp)
require 'sketchup.rb'
require 'extensions.rb'

module HP
  module Materials
    PLUGIN_NAME = 'Hp materials'.freeze unless defined?(PLUGIN_NAME)
    VERSION     = '2.0.2'.freeze unless defined?(VERSION)

    unless file_loaded?(__FILE__)
      ex = SketchupExtension.new(PLUGIN_NAME, 'hp_materials/main')
      ex.description = 'Hút vật liệu (kể cả texture), đổ màu và xóa màu từng chi tiết hoặc cả group, ' \
                       'kể cả group lồng nhiều cấp.'
      ex.version   = VERSION
      ex.creator   = 'HP'
      ex.copyright = '© 2026 HP'
      Sketchup.register_extension(ex, true)
      file_loaded(__FILE__)
    end
  end
end

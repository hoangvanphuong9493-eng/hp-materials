# Hp materials

Plugin SketchUp để **hút vật liệu** (kể cả texture), **đổ màu** và **xóa màu** từng mặt, từng tấm hoặc cả group,
kể cả group lồng nhiều cấp. Plugin được làm để dùng chung với **One Click** và **HP LINK**: plugin
**ghi nhớ màu đã đổ** và tự đổ lại khi One Click vẽ lại tủ (đổi kích thước) hoặc khi HP LINK làm liên kết.

Phiên bản hiện tại: **2.0.2** · Lịch sử phát triển và sửa lỗi: [LICH_SU.md](LICH_SU.md)

## Cài đặt

1. Tải [`dist/Hp_materials_v2.0.2.rbz`](dist/Hp_materials_v2.0.2.rbz).
2. SketchUp → **Extensions → Extension Manager → Install Extension** → chọn file `.rbz`.
   Nếu đang có bản cũ, gỡ bản cũ trước, cài bản mới rồi khởi động lại SketchUp.
3. Plugin chưa có chữ ký số. Nếu SketchUp báo không nạp được: Extension Manager → biểu tượng bánh răng →
   **Loading Policy** → **Approve Unidentified Extensions**.

## Cách dùng

Thanh công cụ **Hp materials** có 4 nút:

| Nút | Chức năng |
|---|---|
| **HP Hút & đổ màu** | Click vào một mặt để lấy vật liệu, sau đó mỗi click là đổ. `Tab`: đổi phạm vi, `Alt+click`: hút màu khác. |
| **HP Xóa màu** | Xóa màu theo phạm vi đang chọn (`Tab` để đổi). |
| **HP Xóa toàn bộ màu** | Đưa tủ / group đang chọn về màu mặc định (giữ màu chỉ dán cạnh, layer riêng và phụ kiện). Không chọn gì = mọi đối tượng đã đổ màu (có hỏi lại). |
| **HP Khôi phục màu** | Đổ lại toàn bộ theo màu đã ghi nhớ cho đối tượng đang chọn (không chọn gì = tất cả). |

Phạm vi đổ / xóa (phím `Tab`, hoặc menu **Extensions → Hp materials → Phạm vi đổ / xóa**):

- **Từng chi tiết (face)**: một mặt.
- **Group/Component con gần nhất**: tấm / group nhỏ nhất chứa mặt đang trỏ.
- **Group/Component ngoài cùng**: group ngoài cùng. Khi đang mở một group để sửa (đã "vào trong"), phạm vi này
  tính từ group đang mở, nên đổ được riêng từng group con.

Có thể đổ bằng **Paint Bucket của SketchUp**: plugin nhận ra công cụ Paint Bucket và ghi nhớ màu vừa đổ như khi
dùng công cụ HP. Đổ Paint Bucket lên một group thì plugin đổ luôn màu đó xuống các mặt bên trong để màu hiện ra.

Menu **Extensions → Hp materials** còn có:

- **Component dùng chung: tự Make Unique** (mặc định bật).
- **Tự động giữ màu khi chỉnh sửa / đổi kích thước** (mặc định bật).
- **Chẩn đoán màu (đối tượng đang chọn)**: luật màu đã nhớ, vật liệu đã từng đổ, **số chỗ đang lệch so với màu
  đã nhớ** (kèm vị trí, màu hiện tại và màu đã nhớ). Dùng khi cần báo lỗi.

## Plugin giữ màu như thế nào

- Màu đổ được ghi vào từ điển riêng `HP_Materials` của **tủ / group gần nhất đang quản lý chi tiết đó**
  (tủ One Click `FujiFrame`, hoặc group đã có ghi nhớ riêng ở trong cùng). Plugin **không sửa** `fuji_dict`
  của One Click hay `HP_LINK_RC1` của HP LINK.
- Chi tiết được nhận diện bằng **khóa ổn định** thay cho thứ tự trong file: `sheet_id`, `node_id`,
  `section_id` của One Click, `origin_face` / `copy_face` của mặt, pháp tuyến mặt. Tấm trùng `sheet_id`
  (do copy) được phân biệt theo vị trí trong tủ.
- Sau mỗi thao tác, plugin tính **màu mong đợi** của từng mặt / group từ các luật đã nhớ (dùng đúng hàm của lúc
  đổ thật) và **chỉ sửa đúng những chỗ lệch**.
- **Bộ nhớ màu chỉ thay đổi khi người dùng chủ động** đổ / xóa (công cụ HP hoặc Paint Bucket). Mọi thay đổi khác
  (One Click vẽ lại, HP LINK làm liên kết, plugin khác) được đưa về đúng màu đã nhớ.
- Một chỗ bị plugin khác đổi lại liên tục: plugin chỉ sửa tối đa 3 lần liên tiếp rồi thôi, riêng chỗ đó
  (không giằng co, không ảnh hưởng phần còn lại).
- Không đụng tới: **mặt dán cạnh** (giữ màu chỉ `edge_color`), **đối tượng có layer riêng** của One Click /
  HP LINK (rãnh, LED, lỗ, bản lề...), **phụ kiện** (component không có thuộc tính One Click: tay nắm, ray...).
  Click thẳng vào các đối tượng này thì vẫn đổ được.
- Mỗi tủ / đối tượng **độc lập**: tủ mới (kể cả tạo lại đúng chỗ tủ cũ, hay đặt vào group đã đổ màu) luôn để màu
  mặc định. Khi One Click đổi kích thước bằng cách tạo group mới và **chép ghi nhớ** của tủ cũ sang, plugin đổ
  lại đúng màu.

## Giới hạn hiện tại

- Đổi vật liệu trong **bảng thuộc tính One Click** sẽ bị đưa về màu đã nhớ. Muốn đổi màu, dùng công cụ HP hoặc
  Paint Bucket.
- Plugin được kiểm tra trên một **bản SketchUp giả lập** (mô phỏng API và cách One Click / HP LINK thay đổi tủ),
  chưa có bộ kiểm tra tự động chạy trên SketchUp / One Click thật. Bộ kiểm tra giả lập dùng trong quá trình phát
  triển (126 điểm kiểm tra) đã bị mất cùng máy làm việc và chưa được đưa vào repo này.
- Hai nút **HP Xóa màu** và **HP Xóa toàn bộ màu** đang dùng chung một icon.

## Cấu trúc mã nguồn

```
hp_materials.rb          Đăng ký extension với SketchUp
hp_materials/
  main.rb                Thanh công cụ, menu, lệnh
  settings.rb            Cấu hình lưu giữa các lần mở SketchUp
  picker.rb              Tìm mặt dưới con trỏ xuyên qua mọi cấp group
  sampler.rb             Hút vật liệu (kể cả texture, màu mặc định)
  sample_tool.rb         Công cụ Hút & đổ màu
  paint_tool.rb          Công cụ đổ / xóa màu theo phạm vi
  painter.rb             Lõi gán vật liệu (đổ, xóa, Make Unique, giữ màu chỉ dán cạnh)
  path_key.rb            Khóa nhận diện ổn định của chi tiết (sheet_id, origin, pháp tuyến...)
  keeper.rb              Ghi nhớ màu và tự đổ lại (theo dõi giao dịch của model)
  diagnostic.rb          Chẩn đoán màu
  icons/                 Icon 16/24 px (PNG) và SVG
dist/
  Hp_materials_v2.0.2.rbz  Gói cài đặt
```

Đóng gói lại file `.rbz` từ mã nguồn:

```bash
zip -r Hp_materials_vX.Y.Z.rbz hp_materials.rb hp_materials
```

Dữ liệu plugin ghi trên mỗi tủ / group (từ điển thuộc tính `HP_Materials`):

- `rules`: JSON, danh sách luật `{ "q": [[khóa, khóa phụ, chỉ số], ...], "k": "face" | "container" | "skip", "m": tên vật liệu | null }`
  (`null` = xóa màu; `q` rỗng = cả tủ / group).
- `hist`: JSON, tên các vật liệu đã từng đổ / bị thay trên đối tượng đó.

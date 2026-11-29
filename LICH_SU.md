# Lịch sử phát triển Hp materials

Tóm tắt cuộc trò chuyện kiểm tra, sửa lỗi và tối ưu plugin, từ bản 1.7.0 tới 2.0.2 (10/2026 – 11/2026).
Mỗi phiên bản ghi: người dùng báo gì, nguyên nhân tìm ra, cách sửa và cách kiểm tra.

**Mục tiêu ban đầu:** hút màu vật liệu ở group của One Click hay group ngoài thì đổ được vào group One Click;
đổi kích thước thì màu vẫn là màu đã đổ lần trước; kiểm tra chức năng xóa toàn bộ màu; không thay đổi thuộc tính
của One Click.

**Cách kiểm tra trong suốt quá trình:** không có SketchUp thật trong môi trường làm việc, nên mỗi lỗi đều được
tái hiện trên một **bản SketchUp giả lập** (mô phỏng API SketchUp, cấu trúc tủ One Click theo file audit thật,
cách One Click vẽ lại tủ và cách HP LINK làm liên kết), rồi mới sửa. Mỗi bản mới đều chạy lại toàn bộ bài thử và
đối chiếu với bản trước để chắc bài thử bắt đúng lỗi. Bộ thử tăng dần từ 10 nhóm tình huống (bản 1.8.0) lên
126 điểm kiểm tra (bản 2.0.2).

---

## 1.7.0 – bản gốc (đầu vào)

Rà soát mã nguồn và file audit cấu trúc tủ One Click (`HP_LINK_oneclick_audit`), tìm thấy:

- Màu được nhớ theo **thứ tự chi tiết** trong group. One Click vẽ lại tủ khi đổi kích thước làm thứ tự và số chi
  tiết thay đổi → plugin bỏ màu riêng từng tấm, đổ cả tủ một màu.
- Đổ một tủ **copy** (dùng chung definition) làm đổi màu cả tủ kia.
- Xóa màu cả tủ vẫn để lại ghi nhớ "xóa màu" → "giằng co" với One Click.
- Đóng rồi mở lại cùng file trong một phiên SketchUp thì chức năng giữ màu không chạy.
- Khi đang mở group để sửa, ghi nhớ có thể gắn nhầm chỗ.

## 1.8.0 (20/10/2026)

- Nhận diện chi tiết bằng **mã của One Click** (`sheet_id`, `node_id`, `section_id`; mặt theo
  `origin_face` / `copy_face`, pháp tuyến) thay cho thứ tự.
- Ghi nhớ gắn vào **tủ One Click** (`FujiFrame`) thay vì group ngoài cùng.
- Tách bản copy dùng chung trước khi đổ (Make Unique).
- Thêm nút **HP Xóa toàn bộ màu**.
- Bắt đầu bộ thử trên SketchUp giả lập (10 nhóm tình huống); bản gốc 1.7.0 trượt 16 điểm kiểm tra.

## 1.8.1

**Người dùng báo:** mất màu chỉ dán cạnh; bỏ nút Đổ màu (hút xong là đổ luôn); xóa màu rồi đổi kích thước thì màu
cũ hiện lại.

- Mặt có `edge_banding` (HP LINK ghi `edge_color`, ví dụ `#07f2f2`) **không bao giờ bị đổ / xóa**; khi đổ hoặc
  khôi phục, mặt dán cạnh được đặt lại đúng vật liệu màu chỉ.
- Gộp **Hút & đổ màu** thành một nút.
- Xóa màu được ghi nhớ thành luật "xóa màu" để đổi kích thước xong không hiện lại.

## 1.8.2

**Người dùng báo:** không xóa màu của các layer được gán trong khung thuộc tính One Click.

- Đối tượng nằm trên **layer riêng** (rãnh, rãnh LED, âm, lỗ, chốt...) giữ nguyên màu khi đổ / xóa cả tấm, cả
  tủ; tấm và khung One Click vẫn đổ được dù nằm trên layer nào; click thẳng vào thì vẫn đổ được.

## 1.9.0 (21/10/2026)

**Người dùng báo:** sau khi xóa vật liệu, đổ lại thì không nhận; yêu cầu kiểm tra toàn bộ chức năng.

- Nguyên nhân: luật "xóa màu" của 1.8.1 xóa luôn màu người dùng đổ lại bằng Paint Bucket / bảng vật liệu One Click.
- Chỉ ép lại màu đã nhớ trong lúc tủ vừa đổi kích thước (và vài giây sau đó); ngoài khoảng đó, màu người dùng tự
  đổi được **học lại**.
- Thu hẹp phần bảo vệ layer: chỉ giữ đối tượng khác layer với mặt chính của tấm (không bảo vệ nhầm tấm có layer).

## 1.9.1

**Người dùng báo:** xóa tủ rồi tạo tủ mới cùng vị trí thì tủ mới không được đổ màu; mọi đối tượng phải độc lập.

- Bỏ chức năng chuyển màu sang tủ tạo lại cùng chỗ.
- Tủ / group mới đặt vào group đã đổ màu không bị lấy màu; màu group ngoài không lan sang tủ bên trong.
- Đổ cả group ngoài thì mỗi tủ One Click bên trong được ghi nhớ màu riêng.

## 1.9.2

**Người dùng báo (ảnh Chẩn đoán màu):** đổi kích thước bị mất màu các chi tiết con.

- Nguyên nhân: One Click đổi kích thước bằng cách **tạo group tủ mới và chép thuộc tính** (cả ghi nhớ màu) của tủ
  cũ sang; plugin coi là tủ mới nên không đổ lại.
- Tủ mới **mang sẵn ghi nhớ màu** → đổ lại đúng màu; tủ mới hoàn toàn (không có ghi nhớ) → giữ mặc định.

## 1.9.3 (11/11/2026)

**Người dùng báo:** kiểm tra khi cài SketchUp 2026; tô màu xong làm liên kết hoặc đổ 2-3 lần vật liệu khác thì
vật liệu bị trả về Default và vật liệu lần đầu đổ.

- Nguyên nhân: HP LINK khi làm liên kết trả mặt về `band_prev_material` (vật liệu lần đầu) hoặc Default; plugin
  tưởng người dùng tự đổi nên **học** màu sai đó.
- Ghi **lịch sử vật liệu đã đổ** cho từng tủ: mặt bị đổi về Default / vật liệu cũ → đổ lại màu đúng; vật liệu mới
  hoàn toàn → học lại. Tối đa 3 lần sửa liên tiếp để không giằng co.
- SketchUp 2026: không có cảnh báo dưới Ruby 3.3 (chế độ nghiêm ngặt, chuỗi bất biến); nạp plugin không lỗi;
  layer mặc định nhận theo đúng đối tượng layer (không phụ thuộc tên "Layer0" / "Untagged" / tên tiếng Việt).

## 1.9.4 (15/11/2026)

**Người dùng báo (kèm file .skp):** tô màu rồi xóa bằng plugin, nhưng sửa đối tượng thì plugin lại đổ lại vật liệu
đã xóa.

- Đọc ghi nhớ trong file: tủ "xóa màu cả tủ" nhưng có thêm hàng chục / hàng trăm luật "mặt = vật liệu cũ" do
  plugin tự học; phụ kiện có luật xóa màu bị đổi thành `[Steel]`.
- Nguyên nhân: khi xóa màu, vật liệu vừa bị xóa không được ghi vào lịch sử; One Click / component gán lại vật liệu
  đó sau khi sửa → plugin tưởng là vật liệu mới của người dùng.
- Mỗi lần đổ / xóa, ghi các vật liệu đang có trên đối tượng vào lịch sử; vùng đã xóa bằng bản cũ (chưa có lịch sử)
  có màu hiện lại → luôn xóa lại.

## 1.9.5

**Người dùng báo:** xóa màu tất cả rồi đổ màu khác bằng SketchUp thì bị trả về Default; vào trong group tổng muốn
đổ riêng một group con thì SketchUp không đổ được, plugin thì lấy màu group tổng.

- Luôn tạo mục lịch sử, kể cả khi đối tượng đang trống màu (trước đó bị coi nhầm là "ghi nhớ bản cũ").
- Nhận biết **Paint Bucket của SketchUp** (công cụ `PaintTool`): mọi màu đổ bằng Paint Bucket được ghi nhớ; đổ
  lên group thì đổ luôn xuống các mặt bên trong.
- Phạm vi "ngoài cùng" tính từ group đang mở để sửa.

## 2.0.0 – viết lại phần giữ màu

**Người dùng báo (kèm file .skp):** sửa đối tượng và làm liên kết thì bị đổi màu rất lung tung; yêu cầu kiểm tra
mọi trường hợp.

Nguyên nhân (đọc từ ghi nhớ của 64 đối tượng trong file và rà lại code):

1. Bước **kiểm tra** và bước **đổ lại** tìm chi tiết theo hai cách khác nhau → sau khi sửa / làm liên kết, hai cách
   cho kết quả khác nhau → đổ lại mãi; sau 3 lần plugin ngừng giữ màu cho **cả tủ**.
2. Mã tấm `sheet_id` trùng rất nhiều (171 mã lặp, có mã lặp 81 lần, do copy) → hai tấm trùng mã trong một tủ thì
   đổ nhầm tấm.
3. Component (ngăn kéo...) nhận diện theo tên definition, đổi sau mỗi lần Make Unique (`Thang#2` → `Thang#25`).
4. Tấm mới khi tủ không có màu cả tủ bị đoán màu theo "vật liệu được đổ nhiều nhất".
5. Đang chọn Paint Bucket mà sửa / làm liên kết → thay đổi của One Click / HP LINK bị ghi nhớ nhầm.

Cách sửa:

- Plugin tính **màu mong đợi** của từng mặt / group bằng đúng hàm dùng để đổ, rồi chỉ sửa chỗ lệch → kiểm tra và
  đổ lại luôn khớp nhau.
- **Bộ nhớ màu chỉ đổi khi người dùng chủ động** (công cụ HP hoặc Paint Bucket); mọi thay đổi khác được đưa về màu
  đã nhớ. Có thay đổi hình học / chi tiết mới thì không coi là Paint Bucket.
- Tấm trùng mã phân biệt theo **vị trí** trong tủ; component nhận theo tên definition đã bỏ đuôi `#N`.
- Tấm mới chỉ lấy màu khi tủ đã được đổ cả tủ.
- **Phụ kiện** (component không có thuộc tính One Click) giữ nguyên vật liệu riêng.
- Giới hạn 3 lần sửa liên tiếp áp dụng **riêng từng chỗ**, không cho cả tủ.
- Chẩn đoán màu hiển thị **số chỗ đang lệch** so với màu đã nhớ.
- Bộ thử: sửa bản SketchUp giả lập cho đúng SketchUp thật (`Group` không phải lớp con của `ComponentInstance`);
  thêm kiểm tra chung "sau khi plugin chạy, mọi đối tượng không còn chỗ lệch nào".

## 2.0.1

**Người dùng báo (ảnh Chẩn đoán màu):** xóa màu, đổ lại rồi hút màu khác đổ lên thì bị trả về Default. Tủ chỉ có
1 luật "xóa màu" và 0 chỗ lệch.

- Nguyên nhân: tủ nằm **bên trong một khung One Click khác**; màu vừa đổ được ghi vào khung ngoài cùng, còn tủ bên
  trong (ghi nhớ "xóa màu") xóa lại.
- Ghi màu vào **tủ gần nhất đang quản lý chi tiết** (tủ One Click / đối tượng có ghi nhớ ở trong cùng).
- So khớp group đang mở theo mã entity, không theo đối tượng Ruby; đường dẫn bị đứt thì tự dò lại, không ghi nhớ
  được thì báo trên thanh trạng thái.

## 2.0.2 (15/11/2026)

**Người dùng báo (ảnh Chẩn đoán màu của một group lớn):** vẫn bị đổ màu về Default; group có luật "xóa màu" và
"Vật liệu đã từng đổ: (chưa có)".

- Nguyên nhân: đổ bằng **Paint Bucket** bên trong một **group copy**; khi mở group copy để sửa, SketchUp **tự Make
  Unique** → các mặt thành entity mới → plugin tưởng có thay đổi cấu trúc nên không ghi nhớ, rồi trả về Default.
- Nhận diện chi tiết bằng **khóa + vị trí trong cấu trúc** (không đổi khi Make Unique) thay cho mã entity.
- Nhận biết Paint Bucket theo cả tên công cụ lẫn mã công cụ (21074).
- Bộ thử: 126 điểm kiểm tra đều đạt; bản 2.0.1 trượt 4 điểm của lỗi này.

---

## Còn lại / hướng tiếp theo

- Chưa kiểm tra được trên SketchUp / One Click / HP LINK thật; mọi kiểm tra là trên bản giả lập.
- Đổi vật liệu bằng bảng thuộc tính One Click bị đưa về màu đã nhớ (đổi màu bằng công cụ HP hoặc Paint Bucket).
- Bộ thử giả lập (126 điểm kiểm tra) bị mất cùng máy làm việc; có thể viết lại và đưa vào repo để kiểm tra tự
  động mỗi lần sửa.
- Hai nút Xóa màu và Xóa toàn bộ màu dùng chung icon.
- Khi báo lỗi: chạy **Chẩn đoán màu** trên đúng tủ / group chứa chỗ bị đổi, ghi rõ đổ bằng công cụ nào và có mở
  vào trong group không, kèm các dòng `[Hp materials]` trong Ruby Console nếu có.

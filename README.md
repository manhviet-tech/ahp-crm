# AHP CRM

Trang chăm sóc khách hàng AHP (một file index.html). Dữ liệu và đăng nhập: Supabase project ahp-crm (nofwbwleegtlsgarobuf).

## Cấu trúc cơ sở dữ liệu
`supabase/migrations` là bản chép đúng các migration đã chạy trên Supabase, theo thứ tự. Để dựng lại trên một project mới, chạy lần lượt theo tên file, rồi triển khai hàm `supabase/functions/crm-admin` (tắt verify JWT) và thêm quản lý đầu tiên vào bảng `crm_invites`. Khi đổi cấu trúc trên Supabase, thêm file migration tương ứng vào đây.

## Tài khoản
- **Quản lý** (`admin`): làm được mọi việc, giao khách, tạo link đặt mật khẩu ở cuối tab “Phân công & tiến độ”.
- **Người tư vấn** (`member`): xem tất cả, chỉ sửa khách giao cho mình.
- **Tài khoản chung cũ** (`shared`): còn dùng được trong lúc chuyển đổi. Khi mọi người đã có mật khẩu riêng, đổi `role` của nó thành `backup`: chỉ còn đọc, để sao lưu hằng đêm vẫn chạy. Khi cần khôi phục dữ liệu, tạm đổi lại thành `shared`.

Quyền được kiểm tra ở cơ sở dữ liệu, không chỉ ở giao diện. Đặt “Ngừng hoạt động” cho một người thì người đó mất quyền vào ngay.

Repo này đang công khai: không đưa dữ liệu khách hàng, bản sao lưu hay mật khẩu vào đây.

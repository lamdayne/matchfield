# Quy ước bảo mật Matchfield

Đây là security target cho modular monolith. Trước khi nói một flow/dependency đã có, phải xác minh trong source và POM.

## Authentication

- Authentication xác định tài khoản đang gửi request. Authorization quyết định tài khoản đó có được làm action trên resource đích không.
- Target là Spring Security với JWT access token ngắn hạn. Repo hiện chưa khai báo Spring Security, nên không giả định filter/configuration đã tồn tại.
- Giữ claim access token tối thiểu: `sub` (user ID), `iss`, `aud`, `iat`, `exp`, và `jti`/session ID nếu dùng.
- Không nhét snapshot dài hạn của mọi quyền team/club vào JWT. Membership và role-permission có thể đổi trước khi token hết hạn.
- Hash mật khẩu bằng thuật toán adaptive được duy trì (ưu tiên Argon2id nếu hỗ trợ; nếu không thì dùng thuật toán được phê duyệt). Không lưu plaintext hoặc mật khẩu đảo ngược được.
- Xác minh issuer/subject của external identity; không tự link chỉ vì email provider trùng, trừ khi policy xác minh email cho phép.

## Authorization và scope

Scope gồm `SYSTEM`, `CLUB`, `TEAM`.

- Role type và permission code do backend định nghĩa rồi seed. System admin cấu hình grant giữa role và permission có sẵn trong `identity.role_permission`.
- Role `SYSTEM` nằm trên `app_user`; role `CLUB` và `TEAM` nằm trên membership tương ứng.
- Resolve scope và ownership resource từ dữ liệu server. Path ID/body chỉ là input, không chứng minh user thuộc scope đó.
- Yêu cầu account `ACTIVE`. Với action club/team, yêu cầu membership `ACTIVE` trong đúng CLB/đội đích rồi kiểm tra role có permission cùng scope.
- Không có kế thừa ngầm giữa các scope. Captain đội A không có quyền đội B hoặc CLB nhờ role đó.
- Mặc định từ chối. Check ở UI chỉ phục vụ hiển thị; backend phải kiểm tra mọi operation được bảo vệ.
- Dùng composite FK có scope cho role-permission mapping và role assignment như tài liệu `database.md`. Vẫn kiểm tra ở application để trả lỗi rõ và phòng thủ nhiều lớp.
- Bảo vệ `SYSTEM_ADMIN` khỏi thay đổi trên UI làm mất quyền quản lý policy. Giới hạn và audit thao tác bootstrap/root-admin.

## Hiệu năng và cache authorization

- Không load permission của mọi user. Chỉ kiểm tra role/membership liên quan tới resource của request.
- Bắt đầu bằng indexed lookup trên PostgreSQL. Chỉ cache map role-to-permission khi thấy cần.
- Nếu cache grant giữa nhiều instance, audit thay đổi và phát event/version invalidation. Thu hồi membership cần có hiệu lực nhanh; không cache membership lâu cho write nhạy cảm.
- Redis là tùy chọn. Dùng cho cache dùng chung hoặc distributed rate limit khi quy mô deploy cần; PostgreSQL vẫn là nguồn dữ liệu chuẩn.

## Chống lạm dụng và dữ liệu nhạy cảm

- Rate limit login, verify, khôi phục mật khẩu, thử mã Match Now, redeem invitation và endpoint dễ bị abuse. Nếu chạy nhiều instance, dùng rate limit phân tán.
- Secret Match Now/invitation phải entropy cao, có hạn, có rate limit và được lưu dưới dạng keyed hash/HMAC, không lưu secret thô dùng lại được.
- Không log password, JWT, refresh token, R2 signed URL, push secret, email/phone đầy đủ hoặc mã Match Now thô.
- Lưu R2 credential và Resend API key trong environment/secret management. Không commit hoặc đưa vào client code.
- Với quy mô deploy hiện tại, dùng secret store của CI và secret manager/environment injection của nền tảng hosting. Xem xét Vault khi cần credential động, rotation/audit tập trung hoặc nhiều service deploy độc lập đủ để justify một secrets platform riêng.
- Mã hóa push endpoint/auth material khi lưu hoặc dùng thiết kế secret storage chuyên biệt.
- Chỉ người tham gia/moderator có quyền xem evidence; download qua signed URL ngắn hạn.
- Giảm PII trong outbox payload, log, audit metadata và idempotency response có thể replay.

## Audit và vận hành

- Ghi audit append-only cho thay đổi role assignment, role-permission, moderation, khóa tài khoản và thao tác quản trị nhạy cảm.
- Cố gắng ghi audit cùng transaction với thay đổi.
- Không trả stack trace, SQL, chi tiết token validation hay provider secret cho client.
- Log security cần hữu ích cho điều tra nhưng không thu thập dữ liệu cá nhân không cần thiết.
- Chốt policy xóa/ẩn danh account, thời gian giữ evidence, revoke token và incident response trước khi launch production.

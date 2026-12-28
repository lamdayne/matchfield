# Quy ước API Matchfield

Đây là convention cho HTTP API public. Trước khi triển khai tooling tùy chọn như OpenAPI, xác minh framework/dependency trong repository.

## Transport và route

- Dùng HTTPS và JSON cho API gọi từ browser.
- Base path đề xuất: `/api/v1`. Giữ version prefix ổn định; chỉ tạo major API version mới khi contract thay đổi không tương thích.
- Dùng resource noun; chỉ lồng path khi resource phụ thuộc parent, ví dụ `/api/v1/teams/{teamId}/activities`.
- Dùng HTTP method theo ý nghĩa: `GET` đọc, `POST` tạo/action, `PUT` thay thế đầy đủ, `PATCH` cập nhật một phần, `DELETE` xóa/revoke.
- Không gọi module khác qua HTTP. Module gọi public Java contract in-process; HTTP dành cho client ngoài app.
- Không lấy tên table/entity persistence làm API contract.

## JSON và kiểu field

- JSON property dùng `camelCase`; enum code ổn định, machine-readable và dùng tiếng Anh.
- Serialize ID Snowflake/64-bit thành decimal string, ví dụ `"123456789012345"`, không dùng JSON number.
- Timestamp dùng ISO-8601 có offset; API trả UTC (`Z`) trừ khi cần giờ local cho trải nghiệm người dùng.
- Tiền biểu diễn bằng integer minor unit kèm currency, ví dụ `{ "amountMinor": 250000, "currency": "VND" }`.
- Không nhận role ID/permission set nội bộ từ client làm căn cứ quyền. Client chỉ gửi business change; backend tự authorize.
- Tránh trả entity dump nhiều null. Tạo response DTO rõ cho từng use case.

## Response và lỗi

- Status code theo convention: `200` đọc/cập nhật, `201` tạo, `202` nhận xử lý async, `204` action thành công không body, `400` input sai, `401` chưa xác thực, `403` không có quyền, `404` không có/không thể truy cập resource, `406` response format không hỗ trợ, `409` conflict state/unique/concurrency, `413` payload quá lớn, `415` content type không hỗ trợ, `422` semantic validation nếu áp dụng nhất quán, `429` rate limited.
- Hiện response dùng envelope `ApiResponse` với `success`, `code`, `message`, `data`; lỗi trả `success=false`, code ổn định và message an toàn cùng HTTP status tương ứng. Message hiện dùng tiếng Anh; chưa trả field violations hoặc request/correlation ID.
- Không lộ stack trace, SQL, tên class nội bộ, secret hoặc chi tiết token validation.
- Phân biệt request sai (`400`), request hợp lệ nhưng state hiện tại không cho phép (`409`), và thiếu quyền (`403`). Có thể trả `404` thay `403` nếu privacy policy cần che resource tồn tại.

## Validation, pagination và idempotency

- Validate request DTO ở boundary và enforce domain invariant lần nữa trong use case/transaction.
- Pagination phải có giới hạn. Ban đầu có thể dùng `page`/`size`; dùng cursor cho feed nhiều dữ liệu hoặc nearby search khi offset tốn kém.
- Sort ổn định, giới hạn page size tối đa.
- Yêu cầu `Idempotency-Key` cho create/redeem/settlement dễ gửi trùng. Gắn key với principal, operation và canonical request hash; từ chối dùng lại key với payload khác.
- Rate limit endpoint nhạy cảm như login, redeem invitation, thử Match Now code.

## Authorization và đa ngôn ngữ

- JWT xác thực principal; permission theo scope đang thay đổi phải được resolve phía server.
- Resource đích quyết định check `SYSTEM`, `CLUB` hay `TEAM`. Xác minh active membership đúng resource rồi mới check permission.
- Không coi việc ẩn nút trên frontend là authorization.
- Dùng translation key/error code cho system message. Theo `Accept-Language` hoặc locale đã lưu (`vi`/`en`); machine code phải ổn định giữa các ngôn ngữ.

## Contract giữa module và tài liệu API

- HTTP API DTO thuộc module sở hữu use case, hoặc HTTP adapter của app nếu project chốt convention đó. Java contract liên module nằm trong `api` package của module sở hữu.
- Không expose JPA entity/repository qua HTTP hoặc public contract module.
- OpenAPI docs phải khớp DTO thật và auth rule. Chưa xác minh OpenAPI tooling có trong repo.
- Mỗi endpoint cần ghi auth requirement, scope ID, pagination, idempotency, errors và state transition.

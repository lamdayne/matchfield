# Quy tắc nghiệp vụ Matchfield

Các rule dưới đây là hướng sản phẩm hiện tại. Giữ implementation và tài liệu đồng bộ; policy chưa chốt phải được đánh dấu thay vì tự đoán.

## Tài khoản, câu lạc bộ và đội

- Một người có một tài khoản và có thể khai báo hồ sơ theo từng môn hỗ trợ.
- Một user có thể là thành viên active của nhiều đội cùng lúc.
- Đội có thể độc lập (`club_id = NULL`) hoặc thuộc một CLB. Một đội không thuộc nhiều CLB.
- Membership CLB và membership đội độc lập. Role đội không cho quyền CLB; role CLB không tự quản lý hoạt động đội.
- Membership có trạng thái pending, active, rejected, left, removed. Chỉ membership active mới cấp quyền theo scope.
- Owner của đội/CLB chỉ có quyền trong resource của mình. Chuyển owner phải tường minh và atomic; mỗi đội/CLB tối đa một owner active.
- Mỗi đội gắn với một sport và có thể chọn sport format. User có thể ở đội của nhiều môn.

## Kèo và điểm danh

- Người có quyền tạo activity cho tập luyện, giao hữu, open play hoặc giải đấu.
- Activity có một hoặc hai bên. Fixture giao hữu có hai bên; tập/open play có thể một bên. Bên có thể trỏ tới team hoặc đại diện người chơi lẻ.
- Activity có giờ bắt đầu và kết thúc; kết thúc phải sau bắt đầu. Venue có thể để trống đến khi chốt.
- Visibility quyết định khả năng tìm thấy: public, unlisted qua link, private. Link mời lưu token đã hash, có thể có hạn/số lượt và hỗ trợ revoke.
- Mỗi user chỉ có một RSVP cho một activity. Trạng thái gồm going, waitlisted, declined, cancelled. Cập nhật thời điểm phản hồi khi user đổi ý.
- Enforce capacity trong transaction. Request đồng thời không được overbook một bên; không chỉ dựa vào COUNT không lock.
- Attendance tách khỏi RSVP, ghi present/no-show/excused, người đánh dấu và thời điểm.
- Schedule commitment có thể cảnh báo trùng giờ. Không hard-block lịch trùng trừ khi policy sản phẩm quyết định rõ.
- Chuyển trạng thái cancelled/completed phải tường minh; không cho client tự nhảy trạng thái tùy ý.

## Tìm đối thủ và Match Now

- Tìm đội theo sport/format, vị trí xấp xỉ, bán kính và trình độ tự khai báo/cấu hình đội.
- Challenge có thể gửi cho đội cụ thể hoặc mở để đội phù hợp tìm thấy. Hai đội có thể đề xuất giờ/sân khác trước khi chốt.
- Mã Match Now ngắn hạn, gắn với đội phát mã và ngữ cảnh trận. Đội khác có quyền nhập mã để gửi request; ghép thành challenge phải atomic.
- Lưu HMAC/hash có key của mã, không lưu mã thô. Bắt buộc expiry, rate limit số lần thử, cấm ghép đội với chính mình và redeem idempotent.
- PostgreSQL là nguồn chuẩn cho trạng thái/redeem code. Nếu thêm Redis, Redis chỉ tăng tốc limit/cache, không phải record bền vững duy nhất.

## Giải đấu và kết quả

- Một competition event có nhiều fixture. Mỗi fixture vẫn có hai bên, kể cả event có nhiều vòng.
- Fixture có thể liên kết activity hoặc tồn tại như trận đã lên lịch bên ngoài.
- Chụp roster tại fixture để việc sửa đội sau này không viết lại lịch sử người tham gia.
- Result submission gắn với fixture và bên báo. Validate JSON điểm theo sport format, không nhận JSON tùy ý.
- Chỉ chuyển kết quả sang verified/completed theo policy đã chọn: ví dụ hai bên xác nhận hoặc admin xử lý dispute. Policy chính xác còn cần chốt.
- Chỉ review được sau khi fixture verify. Mỗi đội review đội đối thủ tối đa một lần mỗi fixture.

## Trust và uy tín

- Review công khai là đội đánh giá đội, gắn với fixture verified. Từ chối review của người không tham gia hoặc trùng chiều.
- Feedback cá nhân mặc định riêng tư, không phải điểm cá nhân công khai ở thiết kế ban đầu.
- Uy tín tính ở cấp đội. Giữ event ledger append-only có lý do và nguồn; điều chỉnh/phục hồi bằng event mới, không sửa event cũ.
- Reputation snapshot là projection có thể rebuild, không phải nguồn chuẩn. Hiển thị số trận/review để người xem hiểu ngữ cảnh điểm.
- Dispute có thể liên quan kết quả, điểm danh/no-show, hành vi hoặc review. Evidence là private và phải kiểm soát truy cập.

## Chi phí và thông báo

- Expense của activity có một người ứng tiền và các khoản share rõ ràng theo user. Lưu VND dạng integer.
- Khi expense được confirm, tổng share phải bằng tổng expense. Settlement ghi nhận hoàn tiền được khai báo/xác nhận; đây chưa phải sổ cái payment provider.
- Ghi notification outbox cùng transaction thay đổi nghiệp vụ. Delivery chạy async, retry idempotent và theo dõi theo channel.
- In-app notification lưu translation key và tham số; render theo locale user (`vi`/`en`). Tôn trọng preference theo category/channel khi policy cho phép.

## Invariant dùng chung

- Authorization dùng đúng target scope và active membership; không suy quyền từ đội/CLB khác.
- Không gọi email/push hay upload file bên trong database transaction dài.
- ID là Snowflake `BIGINT`, API biểu diễn bằng string. Tiền là integer; thời gian lưu UTC.
- Dùng unique constraint/idempotency cho thao tác dễ bị gửi lặp và audit thay đổi admin nhạy cảm.
- Định nghĩa state transition trong domain/application code và thêm database constraint khi phù hợp.

## Quyết định chưa chốt

- Ngưỡng xác nhận kết quả và quyền override khi dispute.
- Schema score JSON theo từng môn; cách xử lý hòa/winner.
- Quy trình đặt sân/thanh toán và settlement expense.
- Thời gian xóa/ẩn danh tài khoản và giữ evidence.
- Lịch trùng chỉ cảnh báo hay chặn cứng.

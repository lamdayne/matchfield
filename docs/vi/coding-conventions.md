# Quy ước code Matchfield

Dùng các convention này cho code mới, trừ khi code lân cận đã có pattern mạnh hơn. Repo vẫn là skeleton nên giữ rule thực tế, không thêm architecture chỉ để mọi module đối xứng.

## Java và Maven

- Target Java 25 và version Maven/Spring Boot khai báo trong `backend/pom.xml`.
- Dùng Maven module đã có. Đọc POM module trước khi thêm dependency hoặc import class module khác.
- Dependency giữa module phải không tạo vòng. Chỉ thêm dependency phục vụ contract cụ thể.
- Source/resource dùng UTF-8.
- Naming Java chuẩn: type `UpperCamelCase`, method/field `lowerCamelCase`, constant uppercase underscore; chọn tên domain rõ, tránh viết tắt khó hiểu.
- Ưu tiên request/response/value data immutable. Java record hợp với DTO/public contract đơn giản; không mặc định dùng record cho persistence entity có mutation.
- Dùng constructor injection. Tránh field injection, service locator và static state mutable của application.
- Không thêm Lombok, MapStruct hay library khác nếu task không cần và project chưa chốt dùng.

## Module và package

- Business rule/use case nằm trong feature module sở hữu.
- `api` là public module contract có chủ đích. Giữ gọn, không phụ thuộc implementation/persistence.
- `internal` là implementation private trong module. Không import internal type từ module khác.
- Repository, ORM entity, database mapping và external provider SDK type để trong internal.
- `common` chỉ dành cho khái niệm nhỏ, nhiều module thực sự dùng. Không đưa domain/service hoặc field dữ liệu của một feature vào đây. `BaseEntity` không áp đặt loại ID; entity nghiệp vụ tự khai báo mapping ID trong module sở hữu.
- `infrastructure` triển khai việc kỹ thuật. Feature module phụ thuộc contract rõ ràng, không chạm implementation infrastructure.
- `matchfield-app` start và compose application; tránh đặt business logic ở đó.
- Chỉ thêm application/domain/adapter package khi chúng làm rõ behavior thật. Không tạo layer trống cho mọi CRUD.

## Application và domain code

- Dùng use-case method thể hiện business intent như `acceptChallenge`, thay vì service/mutation quá generic.
- Transaction bao quanh use case thay đổi state của một module. Provider call, email, push và R2 upload không nằm trong DB transaction dài.
- Chọn aggregate theo consistency/invariant, không phải mỗi table một aggregate. Dùng value object khi có validation/behavior giúp giảm state sai.
- Domain policy không phụ thuộc HTTP request hoặc persistence entity.
- Validate input ở boundary và enforce business invariant trong use case/domain lần nữa.
- Dùng domain/application error code ổn định; web adapter map sang HTTP response.
- State transition tường minh; từ chối transition sai.

## Persistence và configuration

- Persistence adapter/repository nằm trong module sở hữu dữ liệu.
- Dùng DB constraint cho uniqueness và referential/scope integrity; dùng transaction/locking cho rule chịu concurrency.
- Timestamp lưu UTC `TIMESTAMPTZ`, tiền là integer minor unit, ID là Snowflake `BIGINT` theo design.
- Entity nào dùng Snowflake thì đánh dấu field `@Id` bằng `@SnowflakeGenerated`; entity dùng chiến lược khác khai báo generator phù hợp riêng. `@SnowflakeGenerated` là extension riêng của Hibernate; không thêm `@GeneratedValue` cho cùng ID đó.
- Khi đã chốt migration tool, migration file phải versioned và không sửa sau khi đã áp dụng. Đừng tạo migration trước khi kiểm tra setup hiện có.
- Externalize config và secret. Không commit credential thật, token local, URL production kèm secret hoặc private key.
- Không log PII, access token, password, mã invite/Match Now thô, signed URL hay provider secret.

## Security và đa ngôn ngữ

- Coi JWT là principal identity. Không tin role/permission claim là nguồn quyền hiện tại trong team/club.
- Check đúng target scope và active membership trong backend use case/authorization service.
- Role/permission code ổn định, tường minh và có scope. Mặc định deny.
- System text dùng message/resource bundle tiếng Việt và Anh. Catalog label do hệ thống quản lý lưu translation key, không lưu một câu chỉ có một ngôn ngữ.
- Tên/mô tả user tự viết giữ nguyên như đã nhập; không tự dịch/ghi đè.

## Test và quality

- Thêm test focused cho domain invariant, state transition, authorization boundary, idempotency và behavior nhạy concurrency.
- Ưu tiên unit test thường cho domain rule deterministic. Dùng Spring/application/integration test khi phụ thuộc wiring, persistence hoặc security filter.
- Test nằm cùng Maven module và mirror package main trong `src/test/java`.
- Không mặc định mock mọi collaborator; chọn boundary nhỏ nhất kiểm chứng behavior.
- Chạy focused Maven test/build khi task yêu cầu verify. Báo command và kết quả chính xác; không nói test pass nếu chưa chạy.
- Repo chưa chốt formatter/lint tool. Theo style hiện có; không tự thêm formatter/quality plugin khi chưa có quyết định.

## Frontend khi được khởi tạo

- Target là React + TypeScript + Vite, nhưng `web/` hiện chưa có manifest/source. Chưa thêm file frontend trước khi task khởi tạo toolchain.
- Dùng TypeScript strict, UI theo feature và typed API client sau khi chốt conventions.
- Backend vẫn enforce authorization; permission data phía frontend chỉ điều khiển hiển thị.

package com.matchfield.common.response;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.matchfield.common.constant.ErrorCode;
import com.matchfield.common.constant.SuccessCode;
import lombok.*;

@Getter
@Setter
@Builder
@AllArgsConstructor
@NoArgsConstructor
@JsonInclude(JsonInclude.Include.NON_NULL)
public class ApiResponse<T> {

    private boolean success;
    private String code;
    private String message;
    private T data;

    public static <T> ApiResponse<T> success(SuccessCode successCode) {
        return ApiResponse.success(successCode, null);
    }

    public static <T> ApiResponse<T> success(SuccessCode successCode, T data) {
        return ApiResponse.<T>builder()
                .success(Boolean.TRUE)
                .code(successCode.getCode())
                .message(successCode.getMessage())
                .data(data)
                .build();
    }

    public static <T> ApiResponse<T> failure(ErrorCode errorCode) {
        return ApiResponse.failure(errorCode, errorCode.getMessage());
    }

    public static <T> ApiResponse<T> failure(ErrorCode errorCode, String message) {
        return ApiResponse.<T>builder()
                .success(Boolean.FALSE)
                .code(errorCode.getCode())
                .message(message)
                .build();
    }

}

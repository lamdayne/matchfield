package com.matchfield.common.constant;

import lombok.Getter;
import org.springframework.http.HttpStatus;

@Getter
public enum ErrorCode {

    // System - Common
    METHOD_NOT_ALLOWED("METHOD_NOT_ALLOWED", ErrorMessage.METHOD_NOT_ALLOWED, HttpStatus.METHOD_NOT_ALLOWED),
    UNSUPPORTED_MEDIA_TYPE(
            "UNSUPPORTED_MEDIA_TYPE",
            ErrorMessage.UNSUPPORTED_MEDIA_TYPE,
            HttpStatus.UNSUPPORTED_MEDIA_TYPE),
    NOT_ACCEPTABLE("NOT_ACCEPTABLE", ErrorMessage.NOT_ACCEPTABLE, HttpStatus.NOT_ACCEPTABLE),
    ENTITY_NOT_FOUND("ENTITY_NOT_FOUND", ErrorMessage.RESOURCE_NOT_FOUND, HttpStatus.NOT_FOUND),
    INVALID_PARAMETER("INVALID_PARAMETER", ErrorMessage.INVALID_PARAMETER, HttpStatus.BAD_REQUEST),
    FILE_TOO_LARGE("FILE_TOO_LARGE", ErrorMessage.FILE_TOO_LARGE, HttpStatus.CONTENT_TOO_LARGE),
    DATA_INTEGRITY_VIOLATION(
            "DATA_INTEGRITY_VIOLATION",
            ErrorMessage.DATA_INTEGRITY_VIOLATION,
            HttpStatus.CONFLICT),
    CONCURRENT_MODIFICATION(
            "CONCURRENT_MODIFICATION",
            ErrorMessage.CONCURRENT_MODIFICATION,
            HttpStatus.CONFLICT),
    INTERNAL_SERVER_ERROR(
            "INTERNAL_SERVER_ERROR",
            ErrorMessage.UNKNOWN_SYSTEM_ERROR,
            HttpStatus.INTERNAL_SERVER_ERROR);

    private final String code;
    private final String message;
    private final HttpStatus status;

    ErrorCode(String code, String message, HttpStatus status) {
        this.code = code;
        this.message = message;
        this.status = status;
    }

}

package com.matchfield.common.constant;

import lombok.AllArgsConstructor;
import lombok.Getter;
import org.springframework.http.HttpStatus;

@Getter
@AllArgsConstructor
public enum SuccessCode {

    ;

    private final String code;
    private final String message;
    private final HttpStatus status;

}

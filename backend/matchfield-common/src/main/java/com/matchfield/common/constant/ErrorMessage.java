package com.matchfield.common.constant;

public final class ErrorMessage {

    private ErrorMessage() {}

    public static final String UNKNOWN_SYSTEM_ERROR = "Unknown system error";
    public static final String METHOD_NOT_ALLOWED = "This HTTP method is not supported";
    public static final String UNSUPPORTED_MEDIA_TYPE = "The request content type is not supported";
    public static final String NOT_ACCEPTABLE = "The requested response format is not available";
    public static final String INVALID_PARAMETER = "Invalid parameter";
    public static final String INVALID_PARAMETER_TYPE = "%s must be %s";
    public static final String INVALID_STATE = "The data or current state is invalid";
    public static final String INVALID_ARGUMENT = "Invalid argument";
    public static final String INVALID_ID = "%s is invalid: %s";
    public static final String AUTHENTICATION_REQUIRED =
            "Authentication is required or the session is invalid";
    public static final String INVALID_TOKEN = "The token is invalid or has expired";
    public static final String INVALID_CREDENTIALS = "Invalid username or password";
    public static final String ACCESS_DENIED = "You do not have permission to perform this action";
    public static final String INVALID_INPUT_DATA = "Invalid input data";
    public static final String RESOURCE_NOT_FOUND = "The requested resource was not found";
    public static final String DATA_INTEGRITY_VIOLATION = "The data violates a system constraint";
    public static final String CONCURRENT_MODIFICATION =
            "This resource was changed by another request; reload and try again";
    public static final String UPSTREAM_UNAVAILABLE = "A connected service is not responding; please try again later";
    public static final String FILE_TOO_LARGE = "The uploaded file is too large";

}

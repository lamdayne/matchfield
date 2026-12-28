package com.matchfield.infrastructure.id;

import lombok.Getter;
import lombok.Setter;
import org.springframework.boot.context.properties.ConfigurationProperties;

@Setter
@Getter
@ConfigurationProperties(prefix = "matchfield.id.snowflake")
public class SnowflakeProperties {

    /** Defaults to worker 0 for local single-instance development. */
    private long workerId;

}

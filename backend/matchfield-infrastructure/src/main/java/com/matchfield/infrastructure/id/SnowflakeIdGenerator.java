package com.matchfield.infrastructure.id;

import com.matchfield.common.id.IdGenerator;

import java.time.Clock;
import java.time.Instant;
import java.util.Objects;

/**
 * Generates positive 63-bit IDs using timestamp, worker ID, and per-millisecond sequence fields.
 * A worker ID must be unique among all live application instances.
 */
public final class SnowflakeIdGenerator implements IdGenerator {

    private static final long EPOCH_BITS = 41L;
    private static final long WORKER_BITS = 10L;
    private static final long SEQUENCE_BITS = 12L;

    private static final long MAX_WORKER_ID = (1L << WORKER_BITS) - 1;
    private static final long MAX_SEQUENCE = (1L << SEQUENCE_BITS) - 1;
    private static final long MAX_TIMESTAMP_OFFSET = (1L << EPOCH_BITS) - 1;

    private static final long WORKER_SHIFT = SEQUENCE_BITS;
    private static final long TIMESTAMP_SHIFT = WORKER_BITS + SEQUENCE_BITS;

    /** Fixed project epoch: 2026-01-01T00:00:00Z. Keep identical on every instance. */
    private static final long CUSTOM_EPOCH_MILLIS =
            Instant.parse("2026-01-01T00:00:00Z").toEpochMilli();

    private final long workerId;
    private final Clock clock;

    private long lastTimestamp = -1L;
    private long sequence;

    public SnowflakeIdGenerator(long workerId) {
        this(workerId, Clock.systemUTC());
    }

    public SnowflakeIdGenerator(long workerId, Clock clock) {
        if (workerId < 0 || workerId > MAX_WORKER_ID) {
            throw new IllegalArgumentException(
                    "workerId must be between 0 and " + MAX_WORKER_ID + ": " + workerId);
        }

        this.workerId = workerId;
        this.clock = Objects.requireNonNull(clock, "clock must not be null");
    }

    @Override
    public synchronized long nextId() {
        long timestamp = clock.millis();

        if (timestamp < CUSTOM_EPOCH_MILLIS) {
            throw new IllegalStateException("System clock is before the configured Snowflake epoch");
        }
        if (lastTimestamp >= 0 && timestamp < lastTimestamp) {
            throw new IllegalStateException(
                    "System clock moved backwards by " + (lastTimestamp - timestamp) + " ms");
        }

        if (timestamp == lastTimestamp) {
            sequence = (sequence + 1) & MAX_SEQUENCE;
            if (sequence == 0) {
                timestamp = waitUntilNextMillis(lastTimestamp);
            }
        } else {
            sequence = 0;
        }

        long timestampOffset = timestamp - CUSTOM_EPOCH_MILLIS;
        if (timestampOffset > MAX_TIMESTAMP_OFFSET) {
            throw new IllegalStateException("Snowflake timestamp range has been exhausted");
        }

        lastTimestamp = timestamp;
        return (timestampOffset << TIMESTAMP_SHIFT)
                | (workerId << WORKER_SHIFT)
                | sequence;
    }

    private long waitUntilNextMillis(long previousTimestamp) {
        long timestamp = clock.millis();
        while (timestamp <= previousTimestamp) {
            try {
                Thread.sleep(1L);
            } catch (InterruptedException exception) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException(
                        "Interrupted while waiting for the next Snowflake millisecond", exception);
            }
            timestamp = clock.millis();
        }
        return timestamp;
    }
}

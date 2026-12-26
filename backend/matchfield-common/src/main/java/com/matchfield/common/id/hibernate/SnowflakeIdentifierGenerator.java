package com.matchfield.common.id.hibernate;

import com.matchfield.common.id.IdGenerator;
import com.matchfield.common.id.SnowflakeGenerated;
import org.hibernate.engine.spi.SharedSessionContractImplementor;
import org.hibernate.generator.BeforeExecutionGenerator;
import org.hibernate.generator.EventType;
import org.hibernate.generator.EventTypeSets;
import org.hibernate.generator.GeneratorCreationContext;
import org.hibernate.resource.beans.spi.ManagedBeanRegistry;

import java.lang.reflect.Member;
import java.util.EnumSet;

/** Hibernate adapter that delegates to the single application-wide Snowflake generator bean. */
public final class SnowflakeIdentifierGenerator implements BeforeExecutionGenerator {

    private final IdGenerator idGenerator;

    public SnowflakeIdentifierGenerator(
            SnowflakeGenerated annotation,
            Member idMember,
            GeneratorCreationContext creationContext) {
        var registry = creationContext.getServiceRegistry().getService(ManagedBeanRegistry.class);
        if (registry == null) {
            throw new IllegalStateException("Hibernate ManagedBeanRegistry is unavailable");
        }

        this.idGenerator = registry.getBean(IdGenerator.class).getBeanInstance();
    }

    @Override
    public Object generate(
            SharedSessionContractImplementor session,
            Object owner,
            Object currentValue,
            EventType eventType) {
        return idGenerator.nextId();
    }

    @Override
    public EnumSet<EventType> getEventTypes() {
        return EventTypeSets.INSERT_ONLY;
    }
}

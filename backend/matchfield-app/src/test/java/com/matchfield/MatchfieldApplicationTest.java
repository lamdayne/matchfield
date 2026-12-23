package com.matchfield;

import java.util.Locale;
import org.junit.jupiter.api.Test;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.WebApplicationType;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class MatchfieldApplicationTest {
    @Test
    void startsAndLoadsVietnameseAndEnglishMessages() {
        var application = new SpringApplication(MatchfieldApplication.class);
        application.setWebApplicationType(WebApplicationType.NONE);

        try (var context = application.run()) {
            assertTrue(context.isActive());
            var key = "activity.published";
            var team = new Object[] {"Bình Minh"};
            var vi = context.getMessage(key, team, Locale.forLanguageTag("vi-VN"));
            assertEquals("Bình Minh vừa đăng một buổi chơi mới.", vi);
            assertEquals("Bình Minh just scheduled a new activity.",
                    context.getMessage(key, team, Locale.US));
            assertEquals(vi, context.getMessage(key, team, Locale.JAPAN));
        }
    }
}

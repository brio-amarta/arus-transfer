package id.demo.arus;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.*;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.crypto.factory.PasswordEncoderFactories;
import org.springframework.security.provisioning.InMemoryUserDetailsManager;
import org.springframework.security.web.SecurityFilterChain;

import static org.springframework.security.config.Customizer.withDefaults;

@Configuration
class Security {
    @Bean
    InMemoryUserDetailsManager users(@Value("${demo.password}") String password,
                                    @Value("${risk.password}") String internal) {
        var encoder = PasswordEncoderFactories.createDelegatingPasswordEncoder();
        return new InMemoryUserDetailsManager(
                User.withUsername("operator").password(encoder.encode(password)).roles("DEMO").build());
    }

    @Bean
    SecurityFilterChain api(HttpSecurity http) throws Exception {
        // Write handlers only consume JSON. No form, session or cross-origin endpoints.
        return http.csrf(c -> c.disable())
            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(a -> a
                .requestMatchers("/actuator/health", "/actuator/health/liveness", "/actuator/health/readiness", "/error").permitAll()
                .anyRequest().hasRole("DEMO"))
            .httpBasic(withDefaults()).build();
    }
}

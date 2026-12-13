package ru.novivan.diploma.content.upload;

import java.net.URI;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;
import software.amazon.awssdk.auth.credentials.AwsBasicCredentials;
import software.amazon.awssdk.auth.credentials.StaticCredentialsProvider;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.S3Configuration;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;

@Configuration(proxyBeanMethods = false)
@Profile("demo")
@EnableConfigurationProperties(UploadStorageConfiguration.Settings.class)
class UploadStorageConfiguration {
    @Bean
    S3Client uploadS3Client(Settings settings) {
        return S3Client.builder()
                .endpointOverride(settings.endpoint())
                .region(Region.US_EAST_1)
                .credentialsProvider(credentials(settings))
                .serviceConfiguration(serviceConfiguration())
                .build();
    }

    @Bean
    S3Presigner uploadPresigner(Settings settings) {
        return S3Presigner.builder()
                .endpointOverride(settings.endpoint())
                .region(Region.US_EAST_1)
                .credentialsProvider(credentials(settings))
                .serviceConfiguration(serviceConfiguration())
                .build();
    }

    private static S3Configuration serviceConfiguration() {
        return S3Configuration.builder()
                .pathStyleAccessEnabled(true)
                .checksumValidationEnabled(false)
                .build();
    }

    private static StaticCredentialsProvider credentials(Settings settings) {
        return StaticCredentialsProvider.create(AwsBasicCredentials.create(settings.accessKey(), settings.secretKey()));
    }

    @ConfigurationProperties("diploma.upload.s3")
    record Settings(URI endpoint, String bucket, String accessKey, String secretKey) {
    }
}

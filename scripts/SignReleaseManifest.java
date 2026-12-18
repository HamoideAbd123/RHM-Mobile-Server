import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.Key;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.cert.Certificate;
import java.util.Arrays;
import java.util.Base64;

/**
 * Signs an exact release-manifest byte sequence with the same JKS alias that
 * signs the production APK. The private key is never exported to disk.
 */
public final class SignReleaseManifest {
    private SignReleaseManifest() {}

    private static char[] requiredSecret(String name) {
        String value = System.getenv(name);
        if (value == null || value.isEmpty()) {
            throw new IllegalStateException("Missing required signing environment variable: " + name);
        }
        return value.toCharArray();
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 3) {
            throw new IllegalArgumentException(
                "Usage: SignReleaseManifest <manifest.json> <manifest.json.sig> <keystore.jks>"
            );
        }

        Path manifestPath = Path.of(args[0]);
        Path signaturePath = Path.of(args[1]);
        Path keystorePath = Path.of(args[2]);
        if (!Files.isRegularFile(manifestPath) || !Files.isRegularFile(keystorePath)) {
            throw new IllegalArgumentException("Manifest or production keystore is missing");
        }

        char[] storePassword = requiredSecret("ANDROID_KEYSTORE_PASSWORD");
        char[] keyPassword = requiredSecret("ANDROID_KEY_PASSWORD");
        String alias = System.getenv("ANDROID_KEY_ALIAS");
        if (alias == null || alias.isBlank()) {
            throw new IllegalStateException("Missing required signing alias");
        }

        try {
            Key key = null;
            Certificate certificate = null;
            Exception lastFailure = null;
            // keytool defaults to PKCS12 on modern JDKs; retain JKS compatibility.
            for (String type : new String[] {"PKCS12", "JKS"}) {
                try {
                    KeyStore candidate = KeyStore.getInstance(type);
                    try (InputStream input = Files.newInputStream(keystorePath)) {
                        candidate.load(input, storePassword);
                    }
                    if (!candidate.containsAlias(alias)) {
                        continue;
                    }
                    Key candidateKey = candidate.getKey(alias, keyPassword);
                    Certificate candidateCertificate = candidate.getCertificate(alias);
                    if (candidateKey instanceof PrivateKey && candidateCertificate != null) {
                        key = candidateKey;
                        certificate = candidateCertificate;
                        break;
                    }
                } catch (Exception exception) {
                    lastFailure = exception;
                }
            }
            if (!(key instanceof PrivateKey) || certificate == null) {
                throw new IllegalStateException(
                    "Unable to load the configured production keystore alias",
                    lastFailure
                );
            }
            if (!(key instanceof PrivateKey)) {
                throw new IllegalStateException("Configured alias does not contain a private key");
            }
            if (certificate == null) {
                throw new IllegalStateException("Configured alias has no signing certificate");
            }

            Signature signer = Signature.getInstance("SHA256withRSA");
            signer.initSign((PrivateKey) key);
            byte[] manifestBytes = Files.readAllBytes(manifestPath);
            signer.update(manifestBytes);
            byte[] signature = signer.sign();

            // Fail the workflow if the extracted public certificate cannot
            // verify the signature we just created.
            Signature verifier = Signature.getInstance("SHA256withRSA");
            verifier.initVerify(certificate.getPublicKey());
            verifier.update(manifestBytes);
            if (!verifier.verify(signature)) {
                throw new IllegalStateException("Manifest signature self-verification failed");
            }

            Files.createDirectories(signaturePath.getParent());
            Files.writeString(
                signaturePath,
                Base64.getEncoder().encodeToString(signature),
                java.nio.charset.StandardCharsets.US_ASCII
            );

            Arrays.fill(storePassword, '\0');
            Arrays.fill(keyPassword, '\0');
        } finally {
            Arrays.fill(storePassword, '\0');
            Arrays.fill(keyPassword, '\0');
        }
    }
}

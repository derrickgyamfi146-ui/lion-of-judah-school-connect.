# Android release signing

The app must use one permanent Android release keystore for every update. The test-download and production-release workflows use the same four GitHub Actions secrets and the same signing identity.

## Important

- Never commit the keystore file, passwords, or private key to this repository.
- Never generate a new key for an ordinary app update.
- Keep an encrypted backup of the original `release.jks` outside GitHub.
- If the original key is lost, Android may reject future updates over the installed app.
- The routine **Flutter and database checks** workflow produces a debug APK only for build verification. Each hosted runner may use a different generated debug keystore, and the APK uses the development build number. Do not use that artifact for app updates.
- The **Publish Android test download** workflow builds an optimized APK signed with the same permanent key as production. Use that workflow for installable previews and updates.
- Both signed distribution workflows generate the Android version code from the UTC Unix timestamp in seconds, so test and production builds share one increasing sequence. Keep their shared concurrency group intact.

## Create the keystore in Termux

Install a JDK in Termux, then run:

```sh
pkg update
pkg install openjdk-17
keytool -genkeypair -v \
  -keystore "$HOME/release.jks" \
  -alias lion-school-release \
  -keyalg RSA -keysize 2048 -validity 10000
```

Choose strong passwords and keep them safe. The alias in this example is `lion-school-release`.

Encode the keystore for the GitHub secret:

```sh
base64 -w 0 "$HOME/release.jks"
```

Copy the full output privately. Do not paste it into a chat, issue, commit, or public file.

## Add GitHub Actions secrets

Open the repository on GitHub:

**Settings → Secrets and variables → Actions → New repository secret**

Create these four secrets:

| Secret name | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Full base64 output from the command above |
| `ANDROID_KEY_ALIAS` | `lion-school-release` |
| `ANDROID_KEY_PASSWORD` | Password for the key |
| `ANDROID_STORE_PASSWORD` | Password for the keystore |

Do not share these values with anyone. The workflows verify that the keystore and alias are usable without printing the secret values.

## Optional server URL

After the school API is deployed, add a repository Actions variable:

**Settings → Secrets and variables → Actions → Variables → New repository variable**

Name: `SCHOOL_API_BASE_URL`

Value: the school's HTTPS API origin, for example `https://school-api.example.org`. Do not use that example as a real endpoint.

## Publish an installable test download

Open **Actions → Publish Android test download → Run workflow** and enter a new unique test tag, such as `v0.1.6-test`.

The workflow signs an optimized APK with the permanent key and assigns a timestamp-based version code. It can be installed over a previous test APK from the same permanent-key channel, and future production releases use that same key.

## Publish a production release

Open **Actions → Publish signed Android release → Run workflow** and enter a new version tag, such as `v0.2.0`.

The production workflow also requires the API URL and the local-encryption, backup/restore and school-data approval gates to be explicitly verified. It signs both the APK and Android App Bundle with the same permanent key and publishes them to GitHub Releases.

## One-time transition from old debug APKs

An APK installed from an earlier CI debug artifact may have a different runner-generated signing key. Android does not allow an APK signed by a different key to update that installation. The first move to the permanent-key channel may therefore require a one-time uninstall and reinstall. Preserve any local drafts or records first; do not uninstall a device that contains unsynchronized school data. After the permanent-key build is installed, use the signed test and production workflows for all updates.

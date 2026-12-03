# Android release signing

The app must use one permanent Android release keystore for every update.

## Important

- Never commit the keystore file, passwords, or private key to this repository.
- Never generate a new key for an ordinary app update.
- Keep an encrypted backup of the original `release.jks` outside GitHub.
- If the original key is lost, Android may reject future updates over the installed app.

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

Do not share these values with anyone.

## Optional server URL

After the school API is deployed, add a repository Actions variable:

**Settings → Secrets and variables → Actions → Variables → New repository variable**

Name: `SCHOOL_API_BASE_URL`

Value: the school's HTTPS API origin, for example `https://school-api.example.org`. Do not use that example as a real endpoint.

## Publish

Open **Actions → Publish signed Android release → Run workflow** and enter a new version tag, such as `v0.2.0`.

The workflow signs both the APK and Android App Bundle with the same permanent key and publishes them to GitHub Releases. Do not use the separate debug APK workflow for updates to a signed production installation.

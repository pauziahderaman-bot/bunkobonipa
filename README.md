# Bunkobon Reader (unofficial)

Native SwiftUI iOS app (iOS 15+): browses an OPDS catalog (default `https://bunkobon.moe/opds`),
downloads EPUBs, and reads them in a built-in reader (themes, font size, line spacing,
vertical Japanese text, TOC, resume position). You can also import any `.epub` from Files.

## Build the IPA (no Mac needed)
1. Create a new GitHub repository and push the contents of this folder to it (branch `main`).
2. Open the repo's **Actions** tab. The *Build IPA* workflow runs on push (or press *Run workflow*).
3. When it finishes, download the **Bunkobon-ipa** artifact, unzip it to get `Bunkobon.ipa`.
4. Send it to the iPhone and open it with **TrollStore** (Share -> TrollStore -> Install).

The IPA is intentionally unsigned; TrollStore signs it on install.

## Notes
- Catalog URL can be changed in Settings (any OPDS 1.x feed works).
- Books are stored in the app's Application Support folder.

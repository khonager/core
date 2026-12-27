# Windows application packages

Extract the Windows Core preview once and run core.exe. Choose Development in the app’s details, then select Install for Windows or Update for Windows. Core verifies the archive in a temporary directory and checks the selected offer again before switching. Use Open after installation. The executable is checked again before launch. Close the app before updating. Core leaves manually extracted copies and existing data in place. The previews are unsigned. Core itself still needs a new ZIP when its own program changes.

## Reviewed releases

The Windows application feed is windows-v1.json on the catalog/development-v1 branch of khonager/core. Keep games.json independent for existing Linux and Windows releases. Only already approved public repositories and fixed Windows x64 executables are eligible here. The client derives the tag and filename locally. No URL, command, secret, key or private asset belongs in this feed.

For an approved new release, download its official public GitHub release metadata and exact ZIP. From apps/core run the following with Python 3.11 or later.

    python3 tool/windows_inventory.py preview.zip tipstroke.exe SHA256 > inventory.json

Use the ZIP digest in lowercase hexadecimal without its prefix. Verify the GitHub tag against the reviewed source commit, the uploaded asset id, size, SHA-256 and Windows launch results before publishing. Add one row to a copy of the current live feed. Keep all earlier rows in order. Set release.source to the full commit, increment the app serial and feed revision, and use a strictly newer Development version. The files field contains the inventory object. The inventory digest is SHA-256 over the exact compact output of the command, including no newline. Check the result with the production WindowsFeed parser and real Windows installer. Do not replace an existing version or reformat previously published rows.

The HTTPS repository is the publication trust boundary. An inventory digest detects mismatches but provides no separate publisher signature. Core checks the complete extracted tree including DLLs. Limits are 256 KiB per catalog, 128 total releases, 2,048 files per inventory, a 512 MiB archive and 1 GiB expanded. Unexpected path aliases, special files, reparse entries, downgrades, incompatible architectures or missing history block installation. A failed refresh retains the last accepted catalog. Older clients reject unsupported schemas. New policies or a new schema require an updated Core first.

The paired-device allowlist remains independent. Local Windows application support does not grant remote control.

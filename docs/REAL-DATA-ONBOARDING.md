# Local onboarding

The local development installation starts with zero cases. The owner provisions a synthetic business and site and two enabled agents using the backend CLI. Use a private shell and unique throwaway passwords of at least 12 characters. Example usernames are synthetic.

Run from `backend` with the local PostgreSQL profile already started.

```powershell
function Read-SyntheticAccount($username) {
  $secret = Read-Host "Synthetic password for $username" -AsSecureString
  $temp = [System.Net.NetworkCredential]::new('', $secret)
  return @{ username=$username; password=$temp.Password }
}
$ownerAccount = Read-SyntheticAccount 'demo.owner'
@{ business='Synthetic Support Desk'; site='North Desk'; owner=$ownerAccount } |
  ConvertTo-Json -Compress | node tools/dev.mjs bootstrap
$firstAgent = Read-SyntheticAccount 'demo.alpha'
@{ owner=$ownerAccount; agent=$firstAgent } |
  ConvertTo-Json -Compress | node tools/dev.mjs enroll
$secondAgent = Read-SyntheticAccount 'demo.beta'
@{ owner=$ownerAccount; agent=$secondAgent } |
  ConvertTo-Json -Compress | node tools/dev.mjs enroll
$supervisor = Read-SyntheticAccount 'demo.supervisor'
@{ owner=$ownerAccount; agent=$supervisor; role='supervisor' } |
  ConvertTo-Json -Compress | node tools/dev.mjs enroll
Remove-Variable ownerAccount,firstAgent,secondAgent,supervisor
```

Choose ASCII labels in Windows PowerShell 5.1 or configure UTF-8 stdin encoding for non-ASCII labels. Passwords are passed via stdin and hashed by Argon2id. The example keeps them in process memory for enrollment and clears the variables afterward. Keep passwords out of transcripts, shell arguments, source and screenshots. The owner can run `recover` with the same shape as `enroll` and a replacement agent password. Run `revoke` with `agent = @{username='demo.beta'}`. Both retire existing server sessions. Agent operations cannot retire the owner.

Validate the installation with the first agent creating a case, the service restarting, and the second agent opening the same case ID. For a new case without an order, leave the optional text reference blank. For a synthetic reference, check that the detail explicitly labels it unverified.

For an existing local P0 database, stop the API, take a consistent backup, start the SupportFlow database and run `node tools/dev.mjs migrate` from `backend`. Then enroll a synthetic supervisor and run the P1 build. Verify the existing case ID and intake event before continuing. Use a separate restore profile if recovery is required so the original database is available for comparison.

The PostgreSQL data directory and generated role credentials live under `.runtime/supportflow_local`. Treat the profile as private. The dev operator owns backups and data removal. Test backups taken from a dedicated profile can contain synthetic cases, hashes and session digests. Export policies, real employee onboarding, directory mapping and data removal schedules require a separate operating decision. [Architecture and recovery](03-ARCHITECTURE.md)

# ADR-0001: OpenTofu instead of Terraform

**Status:** accepted

**Context.** Terraform moved to the BSL licence in 2023. We want an open-source tool with a
compatible language and providers, and native state encryption (state contains resource IDs
and sometimes sensitive outputs).

**Decision.** Use OpenTofu >= 1.8 for all infrastructure. Remote state in Azure Storage with
Entra ID auth (`use_azuread_auth`), encrypted with the OpenTofu `encryption` block.

**Consequences.** Same providers and HCL as Terraform, so hiring and existing knowledge carry over.
Tooling that calls the `terraform` binary must be pointed at `tofu`. State encryption means the
passphrase must be managed (OpenBao / Key Vault) - losing it means losing the state.

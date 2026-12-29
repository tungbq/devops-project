# Runbook

## Before you start

You need:

- One Azure subscription where you are **Owner**. A second one for the spokes is optional
- The right to create groups in Microsoft Entra
- An Azure DevOps organization, connected to the same Microsoft Entra tenant, where you may create projects
- Terraform, Azure CLI, `git` and `jq`

New Azure DevOps organizations often have no build agent for private projects. Link the organization to your subscription under **Organization settings > Billing**. You then get one agent with 1,800 free minutes a month.

## Deploy

1. Sign in, and prepare the settings:

   ```bash
   az login
   cd bootstrap
   cp terraform.tfvars.example terraform.tfvars   # fill it in
   ```

   If you try this alone, set `allow_self_approval = true`. Otherwise you wait for a second person.

2. Create the base, and read the plan before you say yes:

   ```bash
   terraform init
   terraform apply
   ```

3. You are now a member of a new group. Sign in again so that it counts, then move the state from your computer to Azure:

   ```bash
   az logout && az login
   terraform output -raw backend > backend.tf
   terraform init -migrate-state
   rm terraform.tfstate terraform.tfstate.backup
   ```

4. Push the code as the first pull request, still from the folder `bootstrap`:

   ```bash
   git clone "$(terraform output -raw repository)" ~/landing-zone-code   # git asks you to sign in
   cp -r ../. ~/landing-zone-code/                                       # .gitignore keeps your settings out
   cd ~/landing-zone-code
   git switch -c first-version
   git add . && git commit -m "feat: add landing zone" && git push -u origin first-version
   ```

   From now on, work in `~/landing-zone-code`.

   Open the pull request in Azure DevOps. The pipeline checks the code and shows the plan.

5. Get a review, and merge. The pipeline plans again on `main` and then waits. Read the plan in the step **plan**, and approve it.

6. The last stage runs `verify.sh`. New policies need a few minutes, so it waits up to 20 minutes for each one.

## Verify

From your own computer, in the project folder:

```bash
terraform -chdir=bootstrap output -raw settings > terraform/settings.auto.tfvars.json
terraform -chdir=terraform init -backend-config="storage_account_name=$(terraform -chdir=bootstrap output -raw state_account)"
terraform -chdir=terraform output -json expected > expected.json
./verify.sh expected.json          # from outside, only reads
./verify-inside.sh expected.json   # starts a small machine in each spoke, and deletes it
```

| What is checked | How |
| :-- | :-- |
| The vault refuses the internet | A real request, which the network must refuse |
| The private name leads to the private endpoint | Compares the DNS record with the address of the endpoint |
| Subnets have rules, routes and no hidden way out | Reads the networks |
| Policies refuse | Asks Azure if it would accept seven wrong resources and a correct one, without creating them |
| Rights are as designed | Lists the roles of the pipeline and the app, inherited ones too |
| Logs arrive in the workspace | Reads where the vault and the subscription send their logs |
| From inside, the vault answers and the internet does not | `verify-inside.sh`, from a machine without a public address |

## Change something

Everything goes through a pull request. To add a spoke:

1. Add the team to `teams` in `bootstrap/terraform.tfvars`, and run `terraform apply` there.
2. Add the spoke to `spokes` in `terraform/variables.tf`, with its own `/22` block. Open a pull request.

Members of a group are managed in Microsoft Entra, not here.

If the landing zone needs a role that is not in `terraform/roles.json`, add it there. Then apply `bootstrap` first, because that is where the limit is set.

## When the nightly check fails

The pipeline **drift** shows what is different. To get an email when it fails, subscribe under **Project settings > Notifications**.

- The change was a mistake: run the pipeline **deploy** on `main`, and approve. It puts everything back.
- The change was right: put it into the code with a pull request.

## When something goes wrong

| What you see | Why, and what to do |
| :-- | :-- |
| `AuthorizationFailed` or `403` just after bootstrap | New roles need some minutes. Run it again |
| `AuthorizationPermissionMismatch` when moving the state | You did not sign in again after step 3, or the role is not active yet |
| `RequestDisallowedByPolicy` | A policy works. The message names the rule |
| `ScopeLocked` when you change the state storage | Its settings are locked. Remove the lock `settings-are-fixed` as Owner, apply `bootstrap`, which also sets it again |
| No hosted agent is available | Link the organization to a subscription, see the top of this page |
| The state is locked after a cancelled run | `terraform -chdir=terraform force-unlock <ID>`, after you made sure that nothing is running |

## Remove

```bash
./remove.sh
```

It asks for the name of the landing zone. Then it deletes the landing zone, and after that the Azure DevOps project, the groups, the identities and the state.

It stops when a team group still holds something that Terraform did not create. Delete that first. A vault with purge protection keeps its name for 7 days.

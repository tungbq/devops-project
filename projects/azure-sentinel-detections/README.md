# Catch a break-in on Azure with Microsoft Sentinel

Five alarm rules follow an attacker from the first guessed password to the moment logging is switched off. Each rule is tested against an attack and against normal work before it is deployed.

## The problem

Many companies collect their Azure logs and feel safe. But the alarm rules were clicked together once, and nobody has ever seen one go off. A small typing mistake is enough to make a rule blind, and nothing reports that. Other rules cry wolf every day, until nobody reads the emails.

## What this delivers

- Five rules in plain files, reviewed and versioned like any other code
- A test that replays a full day of logs on Microsoft's own query engine, on the schedule of each rule
- Proof in both directions: every rule names the attacker, and stays silent on normal work that looks the same
- A check of the test itself: 13 typical mistakes are built into the rules, and each one must be noticed
- Terraform that deploys exactly the tested files, connects the logs they need, and sends an email for each incident
- A daily limit on the bill, with a warning when it is reached

```mermaid
flowchart LR
  R[Rule files] --> T[Test: attack and normal day]
  T -->|passed| D[Terraform]
  D --> S[Microsoft Sentinel]
  L[Sign-ins, changes, key vaults] -->|logs| S
  S -->|incident| E[Email]
```

## The attack, step by step

| What the attacker does | Rule that catches it | Similar normal work that stays silent |
| :-- | :-- | :-- |
| Tries passwords on 12 accounts and gets into one ([T1110.003](https://attack.mitre.org/techniques/T1110/003/)) | [password-spray](rules/password-spray.kql) | A whole office mistypes on Monday morning. A stranger tries 12 accounts and never gets in |
| Adds a secret to an app, to keep a way in ([T1098.001](https://attack.mitre.org/techniques/T1098/001/)) | [app-secret-added](rules/app-secret-added.kql) | The owner of an app replaces its secret from the office, then removes the old one from home |
| Makes that app Owner of everything ([T1098.003](https://attack.mitre.org/techniques/T1098/003/)) | [owner-role-granted](rules/owner-role-granted.kql) | The regular admin makes a colleague Owner. A developer hands out read access |
| Reads 14 secrets from the key vault ([T1555.006](https://attack.mitre.org/techniques/T1555/006/)) | [secrets-mass-read](rules/secrets-mass-read.kql) | The nightly pipeline reads its usual 12 secrets. A person opens three |
| Switches off the logs of the vault ([T1685.002](https://attack.mitre.org/techniques/T1685/002/)) | [logging-switched-off](rules/logging-switched-off.kql) | A pipeline replaces the setting within minutes. An old vault is deleted with its settings |

The links lead to MITRE ATT&CK, the public list of attack methods. Sentinel still uses an older version of that list, where the last one is called T1562.008.

## Try it without an Azure account

Needs Docker and Python on an Intel or AMD machine, because Microsoft's engine does not run on ARM. Running it accepts the [licence of the Kusto emulator](https://aka.ms/adx.emulator.license).

```bash
./test/run.sh    # replays the day against every rule
cd terraform && terraform init -backend=false && terraform test
```

All logs in `test/logs` are **synthetic**. They use the column names and types of the real tables, example.com accounts, and addresses reserved for documentation.

To add a rule, write the `.kql` file, describe it in `rules/rules.json`, and add its attack to `test/cases.json`. The test fails if one of the three is missing.

## Use it on Azure

1. **Prepare.** You need Owner on the subscription, Security Administrator in Microsoft Entra, and an Entra ID P1 licence for the sign-in logs.
2. **Deploy.** Copy `terraform.tfvars.example`, list your key vaults, and run `terraform apply`.
3. **Let it learn.** The first sign-in logs can take up to three days to arrive. Three rules compare with the last two weeks, so expect some false alarms at first.
4. **Try one for real.** Delete the diagnostic setting of a test vault and wait for the email.

**What it costs:** Sentinel charges for collected logs, about 5.59 USD per GB in Southeast Asia (list price, December 2026). The activity log and the first 90 days of storage are free. The two email alerts start at about 3 USD a month. At the daily cap, 5 GB by default, collection stops and the rules see nothing until the next day, so keep the cap well above a normal day.

**Which portal:** after 31 March 2027 Sentinel is only available in the Microsoft Defender portal. These rules keep working there, but Defender then decides how alerts are grouped into incidents. Microsoft recommends its newer custom detections for new rules, and has not announced an end for the type used here.

## Status and limits

The rules run in CI on Microsoft's Kusto emulator, which stands in for Sentinel. The infrastructure is tested with a mocked provider and scanned. None of it has run on a **live Azure account** yet, so check the rules against your own logs first.

- A patient attacker can stay below the limits: fewer than 10 accounts in an hour, or fewer than 10 new secrets in about two hours.
- Rules that learn what is normal alert on the first run of a new pipeline, and trust an address that was already used the day before.
- Secrets added to an app by another app are not covered, only those added by people.
- The last rule can miss the removal of the exports that feed it: the activity log and the Entra ID logs. It also stays silent when a setting is replaced by one that records nothing.
- Alerts arrive within minutes to a little over an hour, depending on the rule and on how fast Azure delivers the logs.

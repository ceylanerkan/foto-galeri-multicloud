# foto-galeri-multicloud

A small photo gallery that runs on **Azure and AWS** at the same time. Users sign in with Microsoft Entra ID and upload photos. The files go to AWS S3, an AWS Lambda function creates the thumbnails and reports back to the API on Azure, and the records are kept in Azure Cosmos DB.

The application is deliberately simple. The focus is the cloud architecture: serverless components, no secrets in the code or the repository, all infrastructure in Terraform, and deployment from GitHub Actions without stored cloud keys.

| | |
|---|---|
| Live URL | Not running any more: the environment was removed with `terraform destroy` right after the demo recording, as the assignment asks. The demo video shows it working, and [How to deploy](#how-to-deploy) recreates it. |
| Demo video | https://www.youtube.com/watch?v=6y60ZZHQ7HQ (about 8 minutes, unlisted) |

The user interface is in Turkish.

**Contents:** [Architecture](#architecture) · [Components](#which-component-runs-where-and-why) · [Security](#secrets-and-security) · [Authentication](#authentication) · [Analytics](#analytics) · [Infrastructure](#infrastructure-as-code) · [CI/CD](#cicd) · [How to deploy](#how-to-deploy) · [Cost](#cost) · [Clean-up](#clean-up) · [Improvements](#what-i-would-improve) · [Contributions](#contributions)

## Architecture

```mermaid
flowchart LR
    user(["User / browser"])

    subgraph Google["Google"]
      ga["Google Analytics 4<br/>upload_photo event"]
    end

    subgraph Azure["Azure (Sweden Central)"]
      swa["Static Web Apps<br/>front end (MSAL.js)"]
      entra["Entra ID<br/>SPA + API app registrations"]
      func["Azure Functions<br/>Node.js API"]
      cosmos[("Cosmos DB<br/>photo records")]
      kv["Key Vault"]
    end

    subgraph AWS["AWS (eu-north-1)"]
      s3[("S3 private bucket<br/>uploads/ and thumbnails/")]
      lambda["Lambda<br/>thumbnail generator"]
      sm["Secrets Manager"]
    end

    user -- "HTML, JS" --> swa
    user -- "sign-in, token" --> entra
    user -- "API call with Bearer token" --> func
    user -- "presigned PUT / GET" --> s3
    user -. "gtag" .-> ga
    func -- "managed identity" --> cosmos
    func -- "Key Vault references" --> kv
    s3 -- "ObjectCreated event" --> lambda
    lambda -- "thumbnail" --> s3
    lambda -- "callback secret" --> sm
    lambda -- "POST /api/photos/{id}/processed" --> func
```

### What happens when a photo is uploaded

1. The user signs in with Entra ID. The front end receives an access token for the API scope `access_as_user`.
2. The front end calls `POST /api/photos/upload-url`. The API validates the token, writes a record with `status: "processing"` to Cosmos DB, and returns a presigned S3 upload URL that is valid for 5 minutes.
3. The browser uploads the file **directly to S3**, so it never passes through the API. It then sends the `upload_photo` event to GA4.
4. The S3 `ObjectCreated` event on `uploads/` triggers the **Lambda** function. It writes a thumbnail to `thumbnails/` and calls the API on Azure, authenticated with a shared secret. The record becomes `status: "ready"`.
5. `GET /api/photos` returns the user's own photos with presigned download URLs that are valid for 15 minutes.

### How the two clouds talk to each other

- **Azure → AWS:** the API signs S3 URLs with a restricted AWS identity whose key is stored in Key Vault.
- **AWS → Azure:** the Lambda function calls the API on Azure when a thumbnail is ready.
- **Terraform:** the AWS stack reads the outputs of the Azure stack and writes the cross-cloud secrets to Key Vault.

## Which component runs where, and why

| Requirement | Cloud | Service | Why |
|---|---|---|---|
| Web interface | Azure | Static Web Apps (Free) | Free static hosting with HTTPS and a global CDN. |
| Backend API | Azure | Azure Functions, Flex Consumption (Node.js 22) | Scales to zero, and reaches Cosmos DB and Key Vault through a managed identity. |
| Database | Azure | Cosmos DB for NoSQL (free tier) | 1000 RU/s and 25 GB free. Key-based access is disabled. |
| Authentication | Azure | Microsoft Entra ID | Separate app registrations for the front end and the API. |
| Secrets | Azure + AWS | Key Vault + Secrets Manager | Each cloud's code reads its secrets from its own cloud. |
| Object storage | AWS | S3 (private bucket) | Direct browser uploads with presigned URLs, and events that trigger Lambda. |
| Serverless function | AWS | Lambda, triggered by S3 `ObjectCreated` | Native S3 trigger. It is not exposed over HTTP. |
| Analytics | Google | Google Analytics 4 | Page views and custom events. |
| Logs | Azure + AWS | Application Insights + CloudWatch Logs | A daily cap and 7-day retention respectively keep the cost near zero. |

**Regions.** Azure resources run in Sweden Central and AWS resources in eu-north-1 (Stockholm), so the API and the storage are close to each other. Static Web Apps is available only in a few regions, so it is created in East US 2; its content is served from a global CDN anyway. West Europe was not used because it does not accept new customers on this subscription.

## Secrets and security

There are no secrets in the code, the repository, the Terraform variables or the plain app settings. Every pull request scans the full git history with **gitleaks**.

| Secret | Created by | Stored in | Read by |
|---|---|---|---|
| Access key of the IAM user that signs S3 URLs | Terraform | Azure Key Vault | Function App, through a Key Vault reference |
| Shared secret for the Lambda → API call | Terraform | AWS Secrets Manager and Azure Key Vault | Lambda and the Function App |
| Static Web Apps deployment token | Azure | Not stored; fetched and masked during each deploy | GitHub Actions |

The IAM user can only upload to `uploads/` and read `uploads/` and `thumbnails/` in this one bucket.

Everything else works without keys:

- **GitHub Actions → Azure and AWS:** OIDC. The trust is limited to this repository's `main` branch and pull requests.
- **Function App → Cosmos DB, Key Vault and its own storage:** managed identity with role-based access.
- **My own user → Cosmos DB:** a read-only data role, so that the records can be viewed in the Azure portal.
- **Lambda → S3 and Secrets Manager:** an IAM role that can read `uploads/*`, write `thumbnails/*` and read one secret.

Other measures:

- The bucket blocks all public access and accepts only HTTPS. CORS allows only the site address and `localhost` for development.
- The API accepts only JPEG, PNG and WebP files up to 10 MB, and users can only list their own photos.

> Terraform state contains the secret values it generated. Both state stores are private, encrypted and versioned, and the Azure one does not allow access keys.

## Authentication

- `fotogaleri-web` is the single-page app registration. It uses MSAL.js with the authorization code flow and PKCE.
- `fotogaleri-api` publishes the `access_as_user` scope. The front end is pre-authorized for it, so users see no extra consent screen for the API.
- The API validates every token itself ([api/src/lib/auth.js](api/src/lib/auth.js)): signature against the tenant's public keys, issuer, audience, expiry and scope. A missing or invalid token returns **401**, a missing scope returns **403**.

## Analytics

The front end loads GA4 with `gtag.js` ([frontend/src/analytics.js](frontend/src/analytics.js)).

| Event | Sent when | Parameters |
|---|---|---|
| `upload_photo` (custom) | A file has been uploaded to S3 | `file_type`, `file_size_kb` |
| `view_photo` (custom) | The original photo is opened | `photo_status` |
| `login` | The user returns from the Entra ID sign-in | `method` |

## Infrastructure as code

All application resources on both clouds are created with Terraform. State is remote and locked.

| Stack | Remote state | Contains |
|---|---|---|
| [infra/azure](infra/azure) | Azure Storage | Static Web App, Function App, Cosmos DB, Key Vault, Entra app registrations, role assignments, logging |
| [infra/aws](infra/aws) | S3 with a lock file | S3 bucket and its policies, Lambda and its trigger, IAM role and user, Secrets Manager, the secrets in Key Vault |

The Function App itself is defined with the `azapi` provider. The `azurerm` resource adds a key-based storage setting that conflicts with the managed identity ([known issue](https://github.com/hashicorp/terraform-provider-azurerm/issues/29149)).

Azure is applied first, because the AWS stack needs the API address, the site address and the Key Vault. Destroy runs in the opposite order.

### Created by hand, and why

Terraform cannot create the storage for its own state or the identity that runs it. These resources were created once with the scripts in [bootstrap/](bootstrap).

| Resource | How | Why not Terraform |
|---|---|---|
| Azure resource provider registrations | [azure.ps1](bootstrap/azure.ps1) | Needed on a new subscription before the state storage can be created. |
| Resource group, storage account and container for the Azure state | [azure.ps1](bootstrap/azure.ps1) | State cannot manage its own storage. |
| `github-actions` identity in Entra ID, its OIDC trust and its roles | [azure.ps1](bootstrap/azure.ps1) | This is the identity that runs Terraform. It is Owner of the subscription because Terraform creates role assignments. |
| Two roles for my own user: Key Vault Reader, and Storage Blob Data Contributor on the state storage | [azure.ps1](bootstrap/azure.ps1) | Lets me see secret names (not values) and run `terraform plan` locally. |
| S3 bucket for the AWS state | [aws.ps1](bootstrap/aws.ps1) | State cannot manage its own storage. |
| GitHub OIDC provider and `github-actions-role` | [aws.ps1](bootstrap/aws.ps1) | This is the identity that runs Terraform. |
| GitHub repository variables (identifiers, not secrets) | [github.ps1](bootstrap/github.ps1) | Tell the workflows which accounts to use. |
| Branch protection on `main` | GitHub settings | Repository setting, not a cloud resource. |
| GA4 property and web stream | Google Analytics | Created once in the GA4 console; it holds no infrastructure. |
| Budget alerts of USD 5 on both clouds | Azure and AWS consoles | Had to exist before anything was built. |

## CI/CD

| Workflow | Runs on | What it does |
|---|---|---|
| [pr.yml](.github/workflows/pr.yml) | Pull request to `main` | Lint, tests and build; gitleaks; `terraform fmt`, `validate` and `plan` for both stacks. The plan is posted as a comment on the pull request. |
| [deploy.yml](.github/workflows/deploy.yml) | Merge to `main`, except for documentation-only changes | `terraform apply` on Azure, then AWS; deploys the API and the front end; runs a smoke test. |
| [destroy.yml](.github/workflows/destroy.yml) | Started by hand, needs confirmation | `terraform destroy` on AWS, then Azure. |

Until the Azure stack has been deployed once, the AWS plan on a pull request is shown as "skipped", because it depends on Azure outputs that do not exist yet.

## How to deploy

You need an Azure subscription with admin rights in its Entra tenant, an AWS account, a GitHub repository, a GA4 property, and `az`, `aws`, `gh` and Node.js 22 or newer on Windows.

To deploy your own copy, first change these names, which must be globally unique or point to your own accounts:

- the state storage names, in the bootstrap script parameters, `infra/azure/versions.tf`, `infra/aws/versions.tf` and `infra/aws/providers.tf`
- the repository name and GA4 measurement ID, in the bootstrap script parameters

Then:

1. Sign in: `az login`, `aws login --profile odev` and `gh auth login --scopes workflow`.
2. Check that everything is ready. This changes nothing:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\preflight.ps1
   ```
3. Run the bootstrap scripts once:
   ```powershell
   powershell -ExecutionPolicy Bypass -File bootstrap\azure.ps1
   powershell -ExecutionPolicy Bypass -File bootstrap\aws.ps1
   powershell -ExecutionPolicy Bypass -File bootstrap\github.ps1
   ```
4. Open a pull request. Wait for the checks and read the plan in the comment.
5. Merge it. The deploy workflow creates everything and prints the site address at the end.
6. Set the URL of the GA4 web stream to the site address.
7. Verify the running system. This also changes nothing:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\verify.ps1
   ```

`terraform apply` runs only in GitHub Actions, so that one identity owns the app registrations and writes the secrets.

### Running the tests locally

No cloud account is needed:

```powershell
cd api;         npm ci; npm test; npm run lint
cd ..\lambda;   npm ci; npm test; npm run lint
cd ..\frontend; npm ci; npm run lint; npm run build
```

## Cost

The estimate is about **USD 0.50 per month** if the environment stays on, and it is covered by the free credits of both clouds. There are no virtual machines, NAT gateways, Kubernetes clusters or always-on databases.

| Service | Pricing | Estimate per month |
|---|---|---|
| AWS Secrets Manager | USD 0.40 per secret | USD 0.40 |
| Azure Storage (function package and state) | A few MB | < USD 0.10 |
| S3 | A few MB and few requests | < USD 0.05 |
| Key Vault | USD 0.03 per 10,000 operations | < USD 0.01 |
| Azure Functions | Within the monthly free grant | USD 0 |
| Cosmos DB | Free tier, capped at 1000 RU/s | USD 0 |
| Lambda | Within the free tier (1M requests) | USD 0 |
| Application Insights, CloudWatch Logs | Within the free allowance, capped | USD 0 |
| Static Web Apps, Entra ID, GA4, GitHub Actions | Free | USD 0 |

### Actual cost

The screenshots below were taken on the recording day, 11 December 2026, with the whole environment deployed. They are frames from the demo video; personal details are masked.

**Azure:** the budget `odev-butce` (USD 5 per month) shows USD 0.00 spent, with a forecast under USD 0.01. The portal shows USD 0.00 cost for this month and USD 200 of free credit still available.

![Azure cost](docs/cost-azure.png)

**AWS:** the budget "My Monthly Cost Budget" (USD 5 per month) shows USD 0.01 used. Billing shows USD 0.00 to pay, because all usage is covered by the free plan credits (USD 159.94 left).

![AWS cost](docs/cost-aws.png)

## Clean-up

1. In GitHub, open **Actions → Destroy (elle) → Run workflow** and type `destroy`. This removes all application resources on both clouds.
2. The bootstrap resources cost almost nothing and can stay. To remove them as well:
   ```powershell
   az group delete --name rg-tfstate
   az ad app delete --id (az ad app list --display-name github-actions --query "[0].appId" -o tsv)
   aws iam detach-role-policy --role-name github-actions-role --policy-arn arn:aws:iam::aws:policy/AdministratorAccess --profile odev
   aws iam delete-role --role-name github-actions-role --profile odev
   ```
   Empty and delete the `tfstate-erkan333` bucket in the S3 console, because it keeps old versions of the state. The GitHub OIDC provider in IAM can be deleted there too.

## What I would improve

- **Remove the last long-lived key.** The API could exchange its Azure managed identity token for temporary AWS credentials instead of using an IAM user key from Key Vault.
- **Narrow the CI permissions.** The pipeline identity is Owner on Azure and administrator on AWS. Pull requests should use a separate read-only identity for `plan`.
- **Handle failed events.** If the API is unreachable during all Lambda retries, a photo stays in "processing". A dead-letter queue would catch these.
- **Add a staging environment** and let users delete their photos.

## Contributions

This is a one-person project.

| Member | Contribution |
|---|---|
| Erkan Ceylan | Everything: architecture, application code, Terraform, CI/CD, documentation and demo video |

## Repository layout

```
infra/azure/        Terraform: Azure and Entra ID
infra/aws/          Terraform: AWS and the secrets in Key Vault
api/                REST API (Azure Functions, Node.js)
lambda/             Thumbnail generator (AWS Lambda, Node.js)
frontend/           Single-page app (Vite, MSAL.js, GA4)
bootstrap/          One-time setup scripts
scripts/            Read-only check scripts and the Lambda build script
.github/workflows/  pr.yml, deploy.yml, destroy.yml
```

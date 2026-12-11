# ☁️ cloudnine: Multi-AZ Web Architecture on AWS with Terraform

![Terraform](https://img.shields.io/badge/Terraform-IaC-844FBA?logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-VPC%20%7C%20ALB%20%7C%20EC2-FF9900?logo=amazonwebservices&logoColor=white)
![Nginx](https://img.shields.io/badge/Nginx-Reverse%20Proxy-009639?logo=nginx&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-26.04%20LTS-E95420?logo=ubuntu&logoColor=white)

A production-style, highly available web stack on AWS, defined entirely in Terraform. Traffic enters through an internet-facing **Application Load Balancer**, passes an **Nginx reverse proxy** in the public subnets, and reaches a **backend that lives in private subnets with no public IP**. Everything is duplicated across two Availability Zones, and each private subnet has its own NAT Gateway for outbound access.

One `terraform apply` builds the whole network, security layer, compute and load balancer.

---

## 🏗️ Architecture

![cloudnine architecture](docs/architecture.svg)

### Request flow

1. A client sends `HTTP :80` to the ALB DNS name.
2. The ALB (in both public subnets) forwards to a healthy **frontend** instance in the `frontend-tg` target group.
3. The frontend's Nginx acts as a reverse proxy and forwards the request (`proxy_pass`) to the **backend in the same AZ** on port `8080`, adding `Host`, `X-Real-IP`, `X-Forwarded-For` and `X-Forwarded-Proto` headers.
4. The backend's Nginx serves the application page from a private subnet.

### Outbound flow (private subnets)

Backends have no public IP. Their route table sends `0.0.0.0/0` to the **NAT Gateway in the same AZ**, which is how they reach the internet for package installation during boot, without being reachable from it.

---

## ✨ Features

| Area | What this project does |
|---|---|
| **High availability** | Two AZs, each with its own public subnet, private subnet, NAT Gateway, frontend and backend. Losing one AZ leaves the other serving. |
| **Network isolation** | Public and private subnets, with the application tier on private subnets only. |
| **Per-AZ NAT** | One Elastic IP and NAT Gateway per AZ, with a dedicated private route table per AZ. Egress never crosses AZ boundaries. |
| **Layered security groups** | `alb-sg` → `frontend-sg` → `backend-sg`. Each tier only accepts traffic from the security group of the tier in front of it, not from CIDR ranges. |
| **Health checking** | The ALB checks `GET /` (expects `200–399`). Because `/` is proxied through to the backend, a failing backend also marks its frontend unhealthy, so the ALB stops routing to that AZ. |
| **Hardened metadata** | Backend instances require **IMDSv2** (`http_tokens = "required"`). |
| **Bootstrapped on launch** | Both tiers are configured with `user_data` (Nginx install and config). The frontend template receives the backend's private IP from Terraform. |
| **Always-current AMI** | The Ubuntu AMI is resolved at plan time from Canonical's public SSM parameter. No hard-coded AMI IDs. |
| **Remote state** | State in S3 with native locking (`use_lockfile`), no DynamoDB table needed. |
| **Pinned versions** | Terraform and the AWS provider are pinned for reproducible runs. |
| **Data-driven design** | Subnets, AZs and instances are created with `for_each` over variable maps. Adding an AZ is a variable change, not a code change. |

---

## 🧰 Tech stack

**Terraform** · **AWS** (VPC, Subnets, Internet Gateway, NAT Gateway, Elastic IP, Route Tables, Security Groups, ALB, Target Groups, EC2, SSM Parameter Store, S3) · **Nginx** · **Ubuntu 26.04 LTS** · **Bash (cloud-init user data)**

---

## 📁 Repository structure

```text
.
├── README.md
├── TODO.md
├── docs
│   └── architecture.svg
├── features
└── src
    ├── main.tf
    ├── outputs.tf
    ├── provider.tf
    ├── terraform.tf
    ├── user_data
    │   ├── backend_user_data.sh.tftpl
    │   └── frontend_user_data.sh.tftpl
    └── variables.tf
```

---

## ✅ Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/install) `1.17.1` (pinned in `src/terraform.tf`)
- AWS credentials configured (`aws configure`, environment variables or SSO) with permissions for EC2, VPC, ELB and SSM parameter reads
- **An S3 bucket for remote state.** It must exist before `terraform init`. Update the `bucket` name in the `backend "s3"` block of `src/terraform.tf` to your own (bucket names are globally unique). Enabling versioning on it is recommended.

---

## 🚀 Usage

```bash
# 1. Clone
git clone https://github.com/yussuf-codes/<repo-name>.git
cd <repo-name>/src

# 2. Point the backend at your own state bucket (terraform.tf), then:
terraform init

# 3. Review the plan
terraform plan

# 4. Deploy
terraform apply

# 5. Get the URL
terraform output alb_url
```

### Verify

Give the instances 2–3 minutes after `apply` to finish their `user_data` and pass health checks, then:

```bash
curl "$(terraform output -raw alb_url)"
```

You should get the backend page ("Application is up and running!") served through the ALB and the Nginx proxy. You can also confirm both frontends show **healthy** under *EC2 → Target Groups → `cloudnine-frontend-tg`*.

### Clean up

```bash
terraform destroy
```

> 💸 **Cost note:** NAT Gateways (two of them), the ALB and the EC2 instances are billed while they exist. Destroy the stack when you are done experimenting.

---

## ⚙️ Configuration

| Variable | Description | Default |
|---|---|---|
| `aws_region` | Region to deploy into | `us-east-1` |
| `project_name` | Prefix for resource names and `Name` tags (lowercase kebab-case) | `cloudnine` |
| `vpc_cidr` | VPC CIDR block | `10.0.0.0/16` |
| `public_subnets_cidr` | Map of `AZ → CIDR` for public subnets | `us-east-1a = 10.0.1.0/24`, `us-east-1b = 10.0.2.0/24` |
| `private_subnets_cidr` | Map of `AZ → CIDR` for private subnets | `us-east-1a = 10.0.3.0/24`, `us-east-1b = 10.0.4.0/24` |
| `instance_type` | EC2 instance type for both tiers | `t3.small` |

> **Important:** the keys (AZ names) of `public_subnets_cidr` and `private_subnets_cidr` must match. Each frontend is paired with the backend that has the same key.

### Outputs

| Output | Description |
|---|---|
| `alb_dns_name` | DNS name of the Application Load Balancer |
| `alb_url` | Ready-to-open application URL (`http://<alb-dns-name>`) |

---

## 🔐 Security model

| Layer | Inbound | Outbound |
|---|---|---|
| `alb-sg` | TCP 80 from `0.0.0.0/0` | All |
| `frontend-sg` | TCP 80 **from `alb-sg` only** | All |
| `backend-sg` | TCP 8080 **from `frontend-sg` only** | All |

- Frontends have public IPs (they sit in public subnets) but only accept traffic from the ALB, so they cannot be reached directly from the internet.
- Backends have **no public IP** and are not routable from the internet.
- There is no SSH ingress rule anywhere in the stack.

---

## 🗺️ Roadmap / possible improvements

- [ ] HTTPS: ACM certificate, `443` listener, and an HTTP→HTTPS redirect
- [ ] Encrypt EBS root volumes (`encrypted = true`, optionally with a KMS key)
- [ ] Enforce IMDSv2 on the frontend instances as well
- [ ] Access instances via **SSM Session Manager** (IAM instance profile) instead of SSH
- [ ] Replace standalone instances with **Auto Scaling Groups** and launch templates
- [ ] Restrict egress rules to what each tier needs, and add VPC endpoints
- [ ] ALB access logs and CloudWatch alarms
- [ ] Refactor into reusable modules (`network`, `compute`, `alb`)
- [ ] CI pipeline: `terraform fmt`, `validate`, `tflint` and a plan on pull requests

---

## 🧠 What this project demonstrates

- Designing a multi-AZ network from scratch (VPC, public/private subnetting, routing, NAT)
- Defence in depth with security-group chaining and private compute
- Writing DRY, data-driven Terraform with `for_each` and resource cross-references
- Managing infrastructure state safely (remote S3 backend with locking, pinned versions)
- Bootstrapping instances with templated user data
- Thinking about failure domains and health checks, not just "making it work"

---

## 👤 Author

**Youssef AbdulGhaffar**, DevOps engineer · [GitHub @yussuf-codes](https://github.com/yussuf-codes)

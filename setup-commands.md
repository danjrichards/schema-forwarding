# Infrastructure Setup Commands

This document contains all CLI commands executed to set up the VPC, EC2 instance, and Confluent Cloud Private Link connectivity.

Date: 2026-04-15

## AWS Authentication

```bash
source /usr/local/bin/assume 937249942019/nonprod-administrator
aws sts get-caller-identity
```

## Infrastructure Setup

### AWS VPC and Networking

```bash
# Create VPC
aws ec2 create-vpc --cidr-block 10.0.0.0/16 --region eu-west-1 \
  --tag-specifications 'ResourceType=vpc,Tags=[{Key=Name,Value=danr},{Key=owner-email,Value=drichards@confluent.io}]' \
  --query 'Vpc.VpcId' --output text
# Output: vpc-01df33892c4b72c0f

# Enable DNS hostnames and support
aws ec2 modify-vpc-attribute --vpc-id vpc-01df33892c4b72c0f --enable-dns-hostnames --region eu-west-1
aws ec2 modify-vpc-attribute --vpc-id vpc-01df33892c4b72c0f --enable-dns-support --region eu-west-1

# Create public subnet
aws ec2 create-subnet --vpc-id vpc-01df33892c4b72c0f --cidr-block 10.0.1.0/24 \
  --availability-zone eu-west-1a --region eu-west-1 \
  --tag-specifications 'ResourceType=subnet,Tags=[{Key=Name,Value=danr-public},{Key=owner-email,Value=drichards@confluent.io}]' \
  --query 'Subnet.SubnetId' --output text
# Output: subnet-0c2053a61139bea87

# Create private subnet
aws ec2 create-subnet --vpc-id vpc-01df33892c4b72c0f --cidr-block 10.0.2.0/24 \
  --availability-zone eu-west-1b --region eu-west-1 \
  --tag-specifications 'ResourceType=subnet,Tags=[{Key=Name,Value=danr-private},{Key=owner-email,Value=drichards@confluent.io}]' \
  --query 'Subnet.SubnetId' --output text
# Output: subnet-0673c56a651758fd3

# Create Internet Gateway
aws ec2 create-internet-gateway --region eu-west-1 \
  --tag-specifications 'ResourceType=internet-gateway,Tags=[{Key=Name,Value=danr-igw},{Key=owner-email,Value=drichards@confluent.io}]' \
  --query 'InternetGateway.InternetGatewayId' --output text
# Output: igw-0d30cb9b8e6005342

# Attach Internet Gateway to VPC
aws ec2 attach-internet-gateway --internet-gateway-id igw-0d30cb9b8e6005342 \
  --vpc-id vpc-01df33892c4b72c0f --region eu-west-1

# Create route table for public subnet
aws ec2 create-route-table --vpc-id vpc-01df33892c4b72c0f --region eu-west-1 \
  --tag-specifications 'ResourceType=route-table,Tags=[{Key=Name,Value=danr-public-rt},{Key=owner-email,Value=drichards@confluent.io}]' \
  --query 'RouteTable.RouteTableId' --output text
# Output: rtb-0dd1d6cc753fd2c3e

# Add route to Internet Gateway
aws ec2 create-route --route-table-id rtb-0dd1d6cc753fd2c3e \
  --destination-cidr-block 0.0.0.0/0 --gateway-id igw-0d30cb9b8e6005342 --region eu-west-1

# Associate route table with public subnet
aws ec2 associate-route-table --route-table-id rtb-0dd1d6cc753fd2c3e \
  --subnet-id subnet-0c2053a61139bea87 --region eu-west-1
```

### AWS Security Groups

```bash
# Create security group
aws ec2 create-security-group --group-name danr-sg \
  --description "Security group for danr EC2 instance" \
  --vpc-id vpc-01df33892c4b72c0f --region eu-west-1 \
  --tag-specifications 'ResourceType=security-group,Tags=[{Key=Name,Value=danr-sg},{Key=owner-email,Value=drichards@confluent.io}]' \
  --query 'GroupId' --output text
# Output: sg-0dbcaf5cb91fef093

# Allow SSH access
aws ec2 authorize-security-group-ingress --group-id sg-0dbcaf5cb91fef093 \
  --protocol tcp --port 22 --cidr 0.0.0.0/0 --region eu-west-1

# Allow HTTPS access
aws ec2 authorize-security-group-ingress --group-id sg-0dbcaf5cb91fef093 \
  --protocol tcp --port 443 --cidr 0.0.0.0/0 --region eu-west-1
```

### AWS EC2 Instance

```bash
# Get latest Amazon Linux 2023 AMI
aws ec2 describe-images --owners amazon \
  --filters "Name=name,Values=al2023-ami-2023*-x86_64" "Name=state,Values=available" \
  --region eu-west-1 \
  --query 'Images | sort_by(@, &CreationDate) | [-1].ImageId' --output text
# Output: ami-0442403fb8d244144

# Launch EC2 instance (t3.large - note: t4.large does not exist)
aws ec2 run-instances --image-id ami-0442403fb8d244144 --instance-type t3.large \
  --subnet-id subnet-0c2053a61139bea87 --security-group-ids sg-0dbcaf5cb91fef093 \
  --associate-public-ip-address \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=danr-instance},{Key=owner-email,Value=drichards@confluent.io}]' \
  --region eu-west-1 --query 'Instances[0].InstanceId' --output text
# Output: i-0ad5118f66f74ca2e
```

## Confluent Cloud Setup

### Kafka Cluster

```bash
# Switch to team-emea environment
confluent environment use env-9zj7y5

# Create Enterprise Kafka cluster
confluent kafka cluster create danr-gateway --cloud aws --region eu-west-1 \
  --type enterprise --availability multi-zone
# Output: lkc-xj11jk
```

### Private Link Gateway (Serverless)

```bash
# Create ingress Private Link gateway for serverless connectivity
confluent network gateway create danr-gateway --cloud aws --region eu-west-1 \
  --type ingress-privatelink
# Output: gw-6g548x
# VPC Endpoint Service Name: com.amazonaws.vpce.eu-west-1.vpce-svc-04df18f484adaf763

# Check gateway status
confluent network gateway describe gw-6g548x
```

### AWS VPC Endpoint for Private Link

```bash
# Create VPC endpoint to connect to Confluent Private Link service
aws ec2 create-vpc-endpoint --vpc-id vpc-01df33892c4b72c0f \
  --vpc-endpoint-type Interface \
  --service-name com.amazonaws.vpce.eu-west-1.vpce-svc-04df18f484adaf763 \
  --subnet-ids subnet-0673c56a651758fd3 --security-group-ids sg-0dbcaf5cb91fef093 \
  --region eu-west-1 \
  --tag-specifications 'ResourceType=vpc-endpoint,Tags=[{Key=Name,Value=danr-pl-endpoint},{Key=owner-email,Value=drichards@confluent.io}]' \
  --query 'VpcEndpoint.VpcEndpointId' --output text
# Output: vpce-025667d7c9610510d

# Check VPC endpoint status
aws ec2 describe-vpc-endpoints --vpc-endpoint-ids vpce-025667d7c9610510d \
  --region eu-west-1 --query 'VpcEndpoints[0].State' --output text
# Status: pendingAcceptance

# Add public subnet to VPC endpoint (needed for EC2 instance in public subnet)
aws ec2 modify-vpc-endpoint --vpc-endpoint-id vpce-025667d7c9610510d \
  --add-subnet-ids subnet-0c2053a61139bea87 --region eu-west-1

# Get VPC endpoint DNS entries
aws ec2 describe-vpc-endpoints --vpc-endpoint-ids vpce-025667d7c9610510d \
  --region eu-west-1 --query 'VpcEndpoints[0].DnsEntries' --output json
# Output shows the VPC endpoint DNS name
```

### AWS Route 53 DNS Configuration

Configure DNS resolution for Private Link connectivity as described in the [Confluent AWS PrivateLink Attachment documentation](https://docs.confluent.io/cloud/current/networking/aws-platt.html#step-4-configure-dns).

```bash
# Create Route 53 private hosted zone for Confluent Cloud domain
aws route53 create-hosted-zone \
  --name eu-west-1.aws.private.confluent.cloud \
  --caller-reference "danr-$(date +%s)" \
  --hosted-zone-config PrivateZone=true \
  --vpc VPCRegion=eu-west-1,VPCId=vpc-01df33892c4b72c0f \
  --region eu-west-1 \
  --query 'HostedZone.Id' --output text
# Output: /hostedzone/Z0158035TO2WHKZCGF2I

# Create DNS record configuration file
cat > /tmp/dns-records.json << 'EOF'
{
  "Changes": [
    {
      "Action": "CREATE",
      "ResourceRecordSet": {
        "Name": "*.eu-west-1.aws.private.confluent.cloud",
        "Type": "CNAME",
        "TTL": 60,
        "ResourceRecords": [
          {
            "Value": "vpce-025667d7c9610510d-b5e8v3i4.vpce-svc-04df18f484adaf763.eu-west-1.vpce.amazonaws.com"
          }
        ]
      }
    }
  ]
}
EOF

# Create wildcard CNAME record pointing to VPC endpoint
aws route53 change-resource-record-sets \
  --hosted-zone-id Z0158035TO2WHKZCGF2I \
  --change-batch file:///tmp/dns-records.json \
  --region eu-west-1

# Verify DNS records
aws route53 list-resource-record-sets \
  --hosted-zone-id Z0158035TO2WHKZCGF2I \
  --region eu-west-1 \
  --output table
```

**DNS Configuration Details:**
- **Hosted Zone**: `eu-west-1.aws.private.confluent.cloud` (Private)
- **Hosted Zone ID**: `Z0158035TO2WHKZCGF2I`
- **Wildcard CNAME**: `*.eu-west-1.aws.private.confluent.cloud` → `vpce-025667d7c9610510d-b5e8v3i4.vpce-svc-04df18f484adaf763.eu-west-1.vpce.amazonaws.com`
- **Effect**: All requests to `*.eu-west-1.aws.private.confluent.cloud` (including `lkc-xj11jk.eu-west-1.aws.private.confluent.cloud`) will resolve to the VPC endpoint

## Resource Summary

### AWS Resources (Region: eu-west-1)
- **VPC**: `vpc-01df33892c4b72c0f` (danr, 10.0.0.0/16)
- **Subnets**:
  - Public: `subnet-0c2053a61139bea87` (10.0.1.0/24, eu-west-1a)
  - Private: `subnet-0673c56a651758fd3` (10.0.2.0/24, eu-west-1b)
- **Internet Gateway**: `igw-0d30cb9b8e6005342`
- **Route Table**: `rtb-0dd1d6cc753fd2c3e` (public)
- **Security Group**: `sg-0dbcaf5cb91fef093` (allows SSH, HTTPS)
- **EC2 Instance**: `i-0ad5118f66f74ca2e` (t3.large, Amazon Linux 2023)
  - Public IP: `108.131.79.30`
  - Private IP: `10.0.1.133`
- **VPC Endpoint**: `vpce-025667d7c9610510d` (Private Link to Confluent)
- **Route 53 Hosted Zone**: `Z0158035TO2WHKZCGF2I` (eu-west-1.aws.private.confluent.cloud)
  - Wildcard CNAME: `*.eu-west-1.aws.private.confluent.cloud` → VPC endpoint DNS

### Confluent Cloud Resources (Environment: team-emea - env-9zj7y5)
- **Kafka Cluster**: `lkc-xj11jk` (danr-gateway, Enterprise, multi-zone, eu-west-1)
- **Network Gateway**: `gw-6g548x` (danr-gateway, Ingress Private Link, eu-west-1)
- **VPC Endpoint Service**: `com.amazonaws.vpce.eu-west-1.vpce-svc-04df18f484adaf763`

## Next Steps

1. **Accept VPC Endpoint Connection**: The VPC endpoint `vpce-025667d7c9610510d` is in `pendingAcceptance` state. This connection needs to be accepted through the Confluent Cloud Console:
   - Navigate to Confluent Cloud Console
   - Go to Environments → team-emea → Networking → Gateways
   - Find gateway `gw-6g548x` and accept the pending connection from AWS account `937249942019`

2. **Configure Kafka Cluster**: Once the Private Link connection is established, configure the Enterprise cluster `lkc-xj11jk` for use with your application.

3. **Update EC2 Instance**: SSH into the EC2 instance and install/configure the Schema Registry container and Kafka clients.


```sh
sudo yum install -y docker
sudo mkdir -p /usr/libexec/docker/cli-plugins
sudo curl -SL https://github.com/docker/compose/releases/latest/download/docker-compose-linux-$(uname -m) -o /usr/libexec/docker/cli-plugins/docker-compose
sudo chmod +x /usr/libexec/docker/cli-plugins/docker-compose
```


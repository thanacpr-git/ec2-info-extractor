# EC2 Instance Information Extractor

This script extracts EC2 instance information from multiple AWS accounts and regions, and outputs the data to a CSV file.

## Features

- Extract EC2 instances from multiple AWS accounts
- Support for multiple regions per account
- Outputs detailed instance information including:
  - Instance ID
  - Instance Name (from Name tag)
  - Instance Family and Size
  - Instance Type
  - AMI ID
  - Operating System
  - AWS Region
  - Account Information
  - Instance State

## Prerequisites

1. **AWS CLI** - Must be installed and configured
   ```bash
   # Install AWS CLI (if not already installed)
   curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
   unzip awscliv2.zip
   sudo ./aws/install
   ```

2. **jq** - JSON processor
   ```bash
   # Amazon Linux / RHEL / CentOS
   sudo yum install jq -y
   
   # Ubuntu / Debian
   sudo apt-get install jq -y
   ```

3. **AWS Credentials** - Configure AWS profiles for each account
   ```bash
   aws configure --profile prod-profile
   aws configure --profile dev-profile
   ```

## Configuration

The script supports two authentication methods:

### Method 1: Using IAM Role Assumption (Recommended for AWS Organizations)

This method uses a single master profile to assume the same role name across all target accounts. Perfect for AWS Organizations using `OrganizationAccountAccessRole` or any custom cross-account role with the same name in all accounts.

**config.json** (with role assumption):
```json
{
  "master_profile": "default",
  "assume_role": {
    "enabled": true,
    "role_name": "OrganizationAccountAccessRole",
    "session_name": "EC2-Extraction-Session"
  },
  "accounts": [
    {
      "account_id": "123456789012",
      "account_name": "Production",
      "regions": ["us-east-1", "us-west-2", "ap-southeast-1"]
    },
    {
      "account_id": "210987654321",
      "account_name": "Development",
      "regions": ["us-east-1", "eu-west-1"]
    }
  ],
  "output_file": "ec2_inventory.csv"
}
```

The script will automatically construct the role ARN as: `arn:aws:iam::{account_id}:role/{role_name}`

### Method 2: Using Individual AWS Profiles

This method uses separate AWS CLI profiles for each account.

**config.json** (without role assumption):
```json
{
  "master_profile": "default",
  "assume_role": {
    "enabled": false,
    "role_name": "",
    "session_name": ""
  },
  "accounts": [
    {
      "account_id": "123456789012",
      "account_name": "Production",
      "profile": "prod-profile",
      "regions": ["us-east-1", "us-west-2", "ap-southeast-1"]
    },
    {
      "account_id": "210987654321",
      "account_name": "Development",
      "profile": "dev-profile",
      "regions": ["us-east-1", "eu-west-1"]
    }
  ],
  "output_file": "ec2_inventory.csv"
}
```

### Configuration Parameters

#### Global Settings
- **master_profile**: AWS CLI profile used for role assumption (only used when assume_role.enabled = true)
- **assume_role.enabled**: Set to `true` to use role assumption, `false` to use individual profiles
- **assume_role.role_name**: Name of the IAM role (for documentation purposes)
- **assume_role.session_name**: Session name for the assumed role session
- **output_file**: Name of the output CSV file

#### Per-Account Settings
- **account_id**: AWS Account ID (required)
- **account_name**: Friendly name for the account (required)
- **profile**: AWS CLI profile name (required only when assume_role.enabled = false)
- **regions**: List of AWS regions to scan (required)

**Note:** When `assume_role.enabled = true`, the script automatically constructs the role ARN using the pattern: `arn:aws:iam::{account_id}:role/{role_name}`. This means you only need to specify the role name once in the global settings, and it will be used for all accounts.

## Usage

### Setup for Role Assumption (AWS Organizations)

If you're using AWS Organizations with `OrganizationAccountAccessRole`:

```bash
# 1. Configure your master account credentials
aws configure --profile default
# Enter your master account Access Key ID and Secret Access Key

# 2. Use the config-with-role.json example
cp config-with-role.json config.json

# 3. Edit config.json with your account IDs and regions
nano config.json

# 4. Run the script
./extract_ec2_info.sh
```

### Setup for Individual Profiles

If you're using separate credentials for each account:

```bash
# 1. Configure profiles for each account
aws configure --profile prod-profile
aws configure --profile dev-profile

# 2. Use the config-without-role.json example
cp config-without-role.json config.json

# 3. Edit config.json with your account details
nano config.json

# 4. Run the script
./extract_ec2_info.sh
```

### Basic Usage

```bash
./extract_ec2_info.sh
```

This will use the default `config.json` file in the same directory.

### Using a Custom Config File

```bash
./extract_ec2_info.sh /path/to/custom-config.json
```

## Output

The script generates a CSV file with the following columns:

| Column | Description |
|--------|-------------|
| Account Name | Friendly name of the AWS account |
| Account ID | AWS Account ID |
| Region | AWS Region |
| Instance ID | EC2 Instance ID |
| Instance Name | Value of the 'Name' tag |
| Instance Family | Instance family (e.g., t3, m5, c5) |
| Instance Size | Instance size (e.g., micro, small, large) |
| Instance Type | Full instance type (e.g., t3.micro) |
| AMI ID | Amazon Machine Image ID |
| OS | Operating System (Linux, Windows, Ubuntu, etc.) |
| State | Instance state (running, stopped, etc.) |

### Output File Naming

The output file will be automatically timestamped:
- Format: `ec2_inventory_YYYYMMDD_HHMMSS.csv`
- Example: `ec2_inventory_20260122_143025.csv`

## IAM Permissions Required

### For Role Assumption Method

**Master Account Profile** needs permission to assume roles:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "sts:AssumeRole",
      "Resource": [
        "arn:aws:iam::123456789012:role/OrganizationAccountAccessRole",
        "arn:aws:iam::210987654321:role/OrganizationAccountAccessRole"
      ]
    }
  ]
}
```

**Target Account Roles** (e.g., OrganizationAccountAccessRole) need EC2 read permissions:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ec2:DescribeInstances",
        "ec2:DescribeImages"
      ],
      "Resource": "*"
    }
  ]
}
```

**Trust Relationship** for the target account role:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::MASTER-ACCOUNT-ID:root"
      },
      "Action": "sts:AssumeRole"
    }
  ]
}
```

### For Individual Profile Method

Each AWS profile must have the following permissions:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ec2:DescribeInstances",
        "ec2:DescribeImages"
      ],
      "Resource": "*"
    }
  ]
}
```

### Using OrganizationAccountAccessRole

If you're using AWS Organizations, the `OrganizationAccountAccessRole` is automatically created in member accounts and typically has `AdministratorAccess`. This role can be assumed by the management account, making it perfect for this use case.

## Example Output

```csv
Account Name,Account ID,Region,Instance ID,Instance Name,Instance Family,Instance Size,Instance Type,AMI ID,OS,State
Production,123456789012,us-east-1,i-0123456789abcdef0,web-server-01,t3,medium,t3.medium,ami-0abcdef1234567890,Linux,running
Production,123456789012,us-west-2,i-0fedcba9876543210,app-server-01,m5,large,m5.large,ami-0987654321fedcba0,Ubuntu,running
Development,210987654321,us-east-1,i-0a1b2c3d4e5f6g7h8,test-server,t3,micro,t3.micro,ami-0123456789abcdef0,Amazon Linux,stopped
```

## Troubleshooting

### Error: AWS CLI not found
Install AWS CLI following the prerequisites section.

### Error: jq not found
Install jq using your package manager (yum or apt-get).

### Error: Profile not found
Ensure you have configured the AWS profile:
```bash
aws configure --profile your-profile-name
```

### Error: Failed to assume role
- Verify the role ARN is correct
- Check that the master profile has `sts:AssumeRole` permission
- Ensure the target role's trust policy allows the master account
- Verify the role exists in the target account

### Error: Access Denied
- Verify that your AWS credentials have the required IAM permissions
- If using role assumption, check both master account and target role permissions
- Ensure the role has EC2 read permissions

### No instances found
- Check that the profile/role has access to the specified regions
- Verify that EC2 instances exist in those regions
- Ensure the profile/role has proper permissions

### Testing Role Assumption

Test if you can assume a role manually:
```bash
aws sts assume-role \
  --role-arn arn:aws:iam::123456789012:role/OrganizationAccountAccessRole \
  --role-session-name test-session \
  --profile default
```

If this works, the script should work too.

## Notes

- The script skips terminated instances
- Instances without a Name tag will show "N/A" in the Instance Name column
- The script uses AWS CLI profiles for authentication
- All timestamps are in the format YYYYMMDD_HHMMSS

## License

This script is provided as-is for use in AWS environments.

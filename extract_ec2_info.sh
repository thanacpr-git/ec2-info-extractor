#!/bin/bash

# EC2 Instance Information Extractor
# This script extracts EC2 instance details from multiple AWS accounts and regions

set -e

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default config file
CONFIG_FILE="${1:-config.json}"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# Function to print colored messages
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

# Check if required tools are installed
check_prerequisites() {
    log_info "Checking prerequisites..."
    
    if ! command -v aws &> /dev/null; then
        log_error "AWS CLI is not installed. Please install it first."
        exit 1
    fi
    
    if ! command -v jq &> /dev/null; then
        log_error "jq is not installed. Please install it first."
        exit 1
    fi
    
    log_info "All prerequisites met."
}

# Check if config file exists
check_config() {
    if [ ! -f "$CONFIG_FILE" ]; then
        log_error "Config file '$CONFIG_FILE' not found!"
        exit 1
    fi
    log_info "Using config file: $CONFIG_FILE"
}

# Assume role and get temporary credentials
assume_role() {
    local role_arn=$1
    local session_name=$2
    local profile=$3
    
    log_info "Assuming role: $role_arn"
    
    # Assume role and get credentials
    credentials=$(aws sts assume-role \
        --role-arn "$role_arn" \
        --role-session-name "$session_name" \
        --profile "$profile" \
        --output json 2>/dev/null)
    
    if [ $? -ne 0 ]; then
        log_error "Failed to assume role: $role_arn"
        return 1
    fi
    
    # Export credentials as environment variables
    export AWS_ACCESS_KEY_ID=$(echo "$credentials" | jq -r '.Credentials.AccessKeyId')
    export AWS_SECRET_ACCESS_KEY=$(echo "$credentials" | jq -r '.Credentials.SecretAccessKey')
    export AWS_SESSION_TOKEN=$(echo "$credentials" | jq -r '.Credentials.SessionToken')
    
    log_info "Successfully assumed role"
    return 0
}

# Clear assumed role credentials
clear_assumed_role() {
    unset AWS_ACCESS_KEY_ID
    unset AWS_SECRET_ACCESS_KEY
    unset AWS_SESSION_TOKEN
}

# Extract EC2 information from a specific account and region
extract_ec2_info() {
    local account_id=$1
    local account_name=$2
    local profile=$3
    local region=$4
    local output_file=$5
    local use_role=$6
    local role_arn=$7
    local session_name=$8
    
    log_info "Processing Account: $account_name ($account_id) - Region: $region"
    
    # Assume role if enabled
    if [ "$use_role" == "true" ] && [ -n "$role_arn" ]; then
        if ! assume_role "$role_arn" "$session_name" "$profile"; then
            log_error "Skipping account $account_name due to role assumption failure"
            return 1
        fi
        
        # Get EC2 instances using assumed role (no profile needed)
        instances=$(aws ec2 describe-instances \
            --region "$region" \
            --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==`Name`].Value|[0],InstanceType,ImageId,State.Name,Platform]' \
            --output json 2>/dev/null || echo "[]")
    else
        # Get EC2 instances using profile
        instances=$(aws ec2 describe-instances \
            --profile "$profile" \
            --region "$region" \
            --query 'Reservations[].Instances[].[InstanceId,Tags[?Key==`Name`].Value|[0],InstanceType,ImageId,State.Name,Platform]' \
            --output json 2>/dev/null || echo "[]")
    fi
    
    if [ "$instances" == "[]" ]; then
        log_warn "No instances found in $account_name - $region"
        return
    fi
    
    # Process each instance
    echo "$instances" | jq -r '.[] | @csv' | while IFS=',' read -r instance_id name instance_type ami_id state platform; do
        # Remove quotes from jq output
        instance_id=$(echo "$instance_id" | tr -d '"')
        name=$(echo "$name" | tr -d '"')
        instance_type=$(echo "$instance_type" | tr -d '"')
        ami_id=$(echo "$ami_id" | tr -d '"')
        state=$(echo "$state" | tr -d '"')
        platform=$(echo "$platform" | tr -d '"')
        
        # Skip if instance is terminated
        if [ "$state" == "terminated" ]; then
            continue
        fi
        
        # Extract instance family and size
        instance_family=$(echo "$instance_type" | cut -d'.' -f1)
        instance_size=$(echo "$instance_type" | cut -d'.' -f2)
        
        # Get AMI details to determine OS
        if [ "$use_role" == "true" ] && [ -n "$role_arn" ]; then
            ami_info=$(aws ec2 describe-images \
                --region "$region" \
                --image-ids "$ami_id" \
                --query 'Images[0].[PlatformDetails,Description]' \
                --output json 2>/dev/null || echo '["Unknown","Unknown"]')
        else
            ami_info=$(aws ec2 describe-images \
                --profile "$profile" \
                --region "$region" \
                --image-ids "$ami_id" \
                --query 'Images[0].[PlatformDetails,Description]' \
                --output json 2>/dev/null || echo '["Unknown","Unknown"]')
        fi
        
        os_platform=$(echo "$ami_info" | jq -r '.[0]' | tr -d '"')
        os_description=$(echo "$ami_info" | jq -r '.[1]' | tr -d '"')
        
        # Determine OS type
        if [ "$platform" == "windows" ]; then
            os="Windows"
        elif [[ "$os_platform" == *"Linux"* ]] || [[ "$os_description" == *"Amazon Linux"* ]]; then
            os="Linux"
        elif [[ "$os_description" == *"Ubuntu"* ]]; then
            os="Ubuntu"
        elif [[ "$os_description" == *"Red Hat"* ]] || [[ "$os_description" == *"RHEL"* ]]; then
            os="Red Hat"
        elif [[ "$os_description" == *"CentOS"* ]]; then
            os="CentOS"
        else
            os="$os_platform"
        fi
        
        # Handle empty name
        if [ "$name" == "null" ] || [ -z "$name" ]; then
            name="N/A"
        fi
        
        # Write to CSV
        echo "\"$account_name\",\"$account_id\",\"$region\",\"$instance_id\",\"$name\",\"$instance_family\",\"$instance_size\",\"$instance_type\",\"$ami_id\",\"$os\",\"$state\"" >> "$output_file"
        
        log_info "  Found: $instance_id ($name) - $instance_type - $os"
    done
    
    # Clear assumed role credentials after processing
    if [ "$use_role" == "true" ] && [ -n "$role_arn" ]; then
        clear_assumed_role
    fi
}

# Main function
main() {
    log_info "Starting EC2 Information Extraction..."
    log_info "Timestamp: $TIMESTAMP"
    
    check_prerequisites
    check_config
    
    # Read output file name from config
    output_file=$(jq -r '.output_file' "$CONFIG_FILE")
    
    # Add timestamp to output file
    output_file="${output_file%.csv}_${TIMESTAMP}.csv"
    
    # Create CSV header
    echo "Account Name,Account ID,Region,Instance ID,Instance Name,Instance Family,Instance Size,Instance Type,AMI ID,OS,State" > "$output_file"
    
    log_info "Output will be written to: $output_file"
    
    # Check if role assumption is enabled
    use_role=$(jq -r '.assume_role.enabled' "$CONFIG_FILE")
    role_name=$(jq -r '.assume_role.role_name' "$CONFIG_FILE")
    session_name=$(jq -r '.assume_role.session_name' "$CONFIG_FILE")
    master_profile=$(jq -r '.master_profile' "$CONFIG_FILE")
    
    # Get current account ID (payer/management account)
    current_account_id=$(aws sts get-caller-identity --profile "$master_profile" --query 'Account' --output text 2>/dev/null)
    
    if [ -z "$current_account_id" ]; then
        log_error "Failed to get current account ID. Check your AWS credentials."
        exit 1
    fi
    
    log_info "Current/Payer Account ID: $current_account_id"
    
    if [ "$use_role" == "true" ]; then
        log_info "Role assumption is ENABLED"
        log_info "Master profile: $master_profile"
        log_info "Role name: $role_name"
        log_info "Session name: $session_name"
        log_info "Note: Will skip role assumption for payer account ($current_account_id)"
    else
        log_info "Role assumption is DISABLED - using profiles directly"
    fi
    
    # Read accounts from config file
    accounts_count=$(jq '.accounts | length' "$CONFIG_FILE")
    
    for ((i=0; i<$accounts_count; i++)); do
        account_id=$(jq -r ".accounts[$i].account_id" "$CONFIG_FILE")
        account_name=$(jq -r ".accounts[$i].account_name" "$CONFIG_FILE")
        
        # Check if this is the payer/current account
        is_payer_account=false
        if [ "$account_id" == "$current_account_id" ]; then
            is_payer_account=true
            log_info "Account $account_name ($account_id) is the payer/management account - will use direct access"
        fi
        
        # Build role ARN if role assumption is enabled AND not payer account
        if [ "$use_role" == "true" ] && [ "$is_payer_account" == "false" ]; then
            role_arn="arn:aws:iam::${account_id}:role/${role_name}"
            profile="$master_profile"
            use_role_for_account="true"
        else
            # Use direct access for payer account or when role assumption is disabled
            if [ "$is_payer_account" == "true" ]; then
                profile="$master_profile"
                use_role_for_account="false"
            else
                profile=$(jq -r ".accounts[$i].profile" "$CONFIG_FILE")
                use_role_for_account="false"
            fi
            role_arn=""
        fi
        
        # Get regions for this account
        regions=$(jq -r ".accounts[$i].regions[]" "$CONFIG_FILE")
        
        for region in $regions; do
            extract_ec2_info "$account_id" "$account_name" "$profile" "$region" "$output_file" "$use_role_for_account" "$role_arn" "$session_name"
        done
    done
    
    # Count total instances
    total_instances=$(($(wc -l < "$output_file") - 1))
    
    log_info "Extraction completed!"
    log_info "Total instances found: $total_instances"
    log_info "Results saved to: $output_file"
}

# Run main function
main

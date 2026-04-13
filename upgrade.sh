#!/bin/bash
# Universal Cosmos Chain Upgrade Script
# Modified for catsmile100/tools-cosmos

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Print logo function
printLogo() {
    echo -e "${GREEN}"
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║                    COSMOS CHAIN UPGRADE                      ║"
    echo "║                   Universal Upgrade Tool                     ║"
    echo "║                  github.com/catsmile100                      ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
}

# Print line function
printLine() {
    echo "=============================================================="
}

# Parse command line arguments
while getopts u:b:v:n:o:p:h:i:r: flag; do
  case "${flag}" in
  u) UPD_HEIGHT=$OPTARG ;;      # Upgrade height
  b) BINARY=$OPTARG ;;          # Binary/service name
  v) VERSION=$OPTARG ;;         # Version (optional)
  n) NEW_BIN_PATH=$OPTARG ;;    # New binary path
  o) OLD_BIN_PATH=$OPTARG ;;    # Old binary path
  p) PROPOSAL_API=$OPTARG ;;    # Proposal API endpoint
  h) PROJECT_HOME=$OPTARG ;;    # Project home directory
  i) CHAIN_ID=$OPTARG ;;        # Chain ID (optional)
  r) PORT_RPC=$OPTARG ;;        # RPC port
  *) echo "WARN: unknown parameter: ${OPTARG}" ;;
  esac
done

printLogo

# Telegram notification function
# Create /root/tg.conf with CHAT_ID_ALARM and BOT_TOKEN for notifications
send_telegram() {
    local message=$1
    if [ -f /root/tg.conf ]; then
        source /root/tg.conf
        if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID_ALARM" ]; then
            curl -s -X POST "https://api.telegram.org/bot$BOT_TOKEN/sendMessage" \
                -d chat_id="$CHAT_ID_ALARM" -d text="$message" > /dev/null 2>&1
            echo -e "${GREEN}📱 Telegram: $message${NC}"
        else
            echo -e "${YELLOW}⚠️  Telegram config incomplete${NC}"
        fi
    else
        echo -e "${YELLOW}⚠️  Telegram config not found (/root/tg.conf)${NC}"
    fi
}

# Initialize monitoring variables
prev_time=$(date +%s)
cur_time=0
avg_time=0
block_count=0
last_check_time=0
check_interval=3
proposal_status_checked=false

# Check proposal status function
check_proposal_status() {
    if [ -z "$PROPOSAL_API" ]; then
        echo -e "${YELLOW}⚠️  No proposal API provided, skipping status check${NC}"
        proposal_status_checked=true
        return
    fi
    
    response=$(curl -s -X 'GET' "$PROPOSAL_API" 2>/dev/null)
    if [ $? -ne 0 ]; then
        echo -e "${YELLOW}⚠️  Failed to fetch proposal status${NC}"
        return
    fi
    
    status=$(echo "$response" | jq -r '.proposal.status' 2>/dev/null)

    case "$status" in
        "PROPOSAL_STATUS_REJECTED")
            printLine
            echo -e "${RED}❌ Proposal REJECTED - Terminating upgrade${NC}"
            echo "$(date): Upgrade cancelled - Proposal $PROPOSAL_API was REJECTED" >> "$PROJECT_HOME/upgrade.log"
            send_telegram "🚫 Upgrade cancelled - Proposal REJECTED"
            sleep 900
            [ -n "$TMUX" ] && tmux kill-session
            exit 0
            ;;
        "PROPOSAL_STATUS_PASSED")
            echo -e "${GREEN}✅ Proposal PASSED - Continuing upgrade${NC}"
            proposal_status_checked=true
            ;;
        *)
            echo -e "${YELLOW}⚠️  Proposal status: $status${NC}"
            ;;
    esac
}

# Validate new binary
echo -e "${BLUE}🔍 Validating new binary...${NC}"
while true; do
    if [ ! -f "$NEW_BIN_PATH" ]; then
        echo -e "${RED}❌ Binary not found: $NEW_BIN_PATH${NC}"
        echo -e "${YELLOW}💡 Please ensure the binary is downloaded first${NC}"
        sleep 5
        continue
    fi
    
    VER=$($NEW_BIN_PATH version 2>&1 | tr -d '\n')
    if [[ -n $VER ]]; then
        echo -e "${GREEN}✅ Binary validation successful${NC}"
        echo -e "📦 New version: ${GREEN}$VER${NC}"
        echo -e "🏠 Home path: ${GREEN}$PROJECT_HOME${NC}"
        echo -e "🌐 RPC port: ${GREEN}$PORT_RPC${NC}"
        echo -e "📁 New binary: ${GREEN}$NEW_BIN_PATH${NC}"
        echo -e "📁 Old binary: ${GREEN}$OLD_BIN_PATH${NC}"
        [ -n "$PROPOSAL_API" ] && echo -e "🔗 Proposal API: ${GREEN}$PROPOSAL_API${NC}"
        break
    else
        echo -e "${RED}❌ Binary validation failed - cannot get version${NC}"
        echo -e "${YELLOW}💡 Please build/download the binary first${NC}"
        sleep 5
    fi
done

printLine
echo -e "${BLUE}🚀 UPGRADE MONITORING STARTED${NC}"
echo -e "📊 Target height: ${GREEN}$UPD_HEIGHT${NC}"
echo -e "🔄 Target version: ${GREEN}$VER${NC}"
printLine
echo -e "${YELLOW}⚠️  Do not kill this session with CTRL+C${NC}"
echo -e "${GREEN}💡 To detach: CTRL+B D (tmux) or CTRL+A D (screen)${NC}"
printLine
sleep 2

# Main monitoring loop
echo -e "${BLUE}🔍 Starting height monitoring...${NC}"
for((;;)); do
    # Get current height
    height=$(curl -s "localhost:$PORT_RPC/status" | jq -r '.result.sync_info.latest_block_height' 2>/dev/null)
    
    # Validate height
    if ! [[ "$height" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}❌ Failed to get current height from RPC${NC}"
        sleep 10
        continue
    fi
    
    # Check proposal status periodically
    if ! $proposal_status_checked && (( cur_time - last_check_time > check_interval )); then
        check_proposal_status
        last_check_time=$cur_time
    fi

    # Calculate timing
    cur_time=$(date +%s)
    time_interval=$((cur_time - prev_time))
    prev_time=$cur_time
    
    # Update average block time
    if [ $block_count -gt 0 ]; then
        avg_time=$(( (avg_time * block_count + time_interval) / (block_count + 1) ))
    else
        avg_time=$time_interval
    fi
    block_count=$((block_count + 1))

    # Calculate remaining time
    remaining_blocks=$((UPD_HEIGHT - height))
    remaining_time=$((remaining_blocks * avg_time))
    
    # Format time display
    if [ $remaining_time -gt 0 ]; then
        readable_time=$(printf "%dd %dh %dm %ds" \
            $((remaining_time/86400)) \
            $((remaining_time%86400/3600)) \
            $((remaining_time%3600/60)) \
            $((remaining_time%60)))
    else
        readable_time="0s"
    fi

    # Display status
    echo -e "📊 Current: ${GREEN}$height${NC} | Target: ${BLUE}$UPD_HEIGHT${NC} | Remaining: ${YELLOW}$remaining_blocks blocks${NC}"
    echo -e "⏱️  ETA: ${BLUE}$readable_time${NC} | Avg block time: ${BLUE}${avg_time}s${NC}"
    echo ""

    # Check if upgrade height reached
    if ((height >= UPD_HEIGHT)); then
        if $proposal_status_checked || [[ -z "$PROPOSAL_API" ]]; then
            printLine
            echo -e "${GREEN}🎯 UPGRADE HEIGHT REACHED!${NC}"
            echo -e "${BLUE}🔄 Starting upgrade process...${NC}"
            
            # Backup old binary
            if [ -f "$OLD_BIN_PATH" ]; then
                backup_path="${OLD_BIN_PATH}.backup.$(date +%Y%m%d_%H%M%S)"
                echo -e "${YELLOW}💾 Backing up old binary to: $backup_path${NC}"
                sudo cp "$OLD_BIN_PATH" "$backup_path"
            fi
            
            # Replace binary
            echo -e "${BLUE}🔄 Replacing binary...${NC}"
            sudo mv "$NEW_BIN_PATH" "$OLD_BIN_PATH"
            
            # Restart service
            echo -e "${BLUE}🔄 Restarting service: $BINARY${NC}"
            sudo systemctl restart "$BINARY"
            
            printLine
            echo -e "${GREEN}✅ UPGRADE COMPLETED SUCCESSFULLY!${NC}"
            echo -e "${GREEN}🎉 Node upgraded to $VER and service restarted${NC}"
            
            # Log and notify
            echo "$(date): Node successfully upgraded to $VER" >> "$PROJECT_HOME/upgrade.log"
            send_telegram "🎉 $BINARY upgraded to $VER - Service restarted successfully!"
            
            printLine
            echo -e "${YELLOW}⏳ Session will terminate in 15 minutes${NC}"
            break
        else
            echo -e "${RED}❌ Upgrade cancelled - Proposal status check failed${NC}"
            sleep 900
            [ -n "$TMUX" ] && tmux kill-session
            exit 0
        fi
    fi

    sleep 4
done

# Auto-terminate session
sleep 900
[ -n "$TMUX" ] && tmux kill-session

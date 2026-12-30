
#!/bin/bash

# Only the owner can access newly created files
umask 077

# Move to the script's directory
cd "$(dirname "$0")" || exit 1

# Configuration
SERVICE="${1:-nginx}"
PORT="${2:-80}"
DISK_LIMIT=80
EXIT_CODE=0

# Create required directories
mkdir -p logs reports archives || exit 1

# Generate timestamp
TIMESTAMP=$(date +"%Y-%m-%d_%H-%M-%S")

REPORT="reports/health_report_$TIMESTAMP.log"

# Save output to report and display in terminal
exec > >(tee "$REPORT") 2>&1

echo "================================"
echo "       SERVER HEALTH REPORT"
echo "================================"
echo "Date: $(date)"
echo "Hostname: $(hostname)"

# 1. Disk usage check
echo ""
echo "--- DISK USAGE ---"

df -h /

DISK_USAGE=$(df -P / | awk 'NR==2 {print $5}' | tr -d '%')

if [ "$DISK_USAGE" -gt "$DISK_LIMIT" ]; then
    echo "FAIL: Disk usage exceeds 80%"
    EXIT_CODE=1
else
    echo "PASS: Disk usage is ${DISK_USAGE}%"
fi

# 2. Memory check
echo ""
echo "--- MEMORY USAGE ---"

free -h

# 3. Service check
echo ""
echo "--- SERVICE CHECK ---"

if service "$SERVICE" status > /dev/null 2>&1; then
    echo "PASS: $SERVICE is running"
else
    echo "FAIL: $SERVICE is not running"
    EXIT_CODE=1
fi

# 4. Port check
echo ""
echo "--- PORT CHECK ---"

if ss -H -ltn "sport = :$PORT" | grep -q .; then
    echo "PASS: Port $PORT is listening"
else
    echo "FAIL: Port $PORT is not listening"
    EXIT_CODE=1
fi

# 5. Archive old logs
echo ""
echo "--- LOG ARCHIVING ---"

while IFS= read -r -d '' LOG_FILE; do

    FILE_NAME=$(basename "$LOG_FILE")

    ARCHIVE="archives/${FILE_NAME}_${TIMESTAMP}.tar.gz"

    if tar -czf "$ARCHIVE" "$LOG_FILE"; then
        rm -- "$LOG_FILE"
        echo "Archived: $LOG_FILE"
    else
        echo "FAIL: Unable to archive $LOG_FILE"
        EXIT_CODE=1
    fi

done < <(find logs/ -maxdepth 1 -type f \
    -name "*.log" ! -name "server.log" \
    -mtime +7 -print0)

echo "Log archive check completed"

# 6. Final result
echo ""
echo "================================"

if [ "$EXIT_CODE" -eq 0 ]; then
    echo "FINAL STATUS: PASS"
else
    echo "FINAL STATUS: FAIL"
fi

echo "Report saved to: $REPORT"
echo "================================"

exit "$EXIT_CODE"

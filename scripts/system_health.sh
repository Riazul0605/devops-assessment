
#!/usr/bin/env bash
set -euo pipefail

trap 'echo "[CRITICAL] health script execution failed" >&2; exit 2' ERR

DISK=80
CPU=90
MEM=85
JSON=false
LOG_FILE="${LOG_FILE:-./health_log.txt}"

usage() {
    echo "Usage: $0 [--disk N] [--cpu N] [--mem N] [--json] [--log FILE] [--help]"
}

# Parse arguments
while (($#)); do
    case "$1" in
        --disk|--cpu|--mem|--log)
            if (($# < 2)) || [[ "$2" == --* ]]; then
                echo "Missing value for $1" >&2
                usage >&2
                exit 2
            fi

            case "$1" in
                --disk) DISK="$2" ;;
                --cpu)  CPU="$2" ;;
                --mem)  MEM="$2" ;;
                --log)  LOG_FILE="$2" ;;
            esac
            shift 2
            ;;
        --json)
            JSON=true
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# Validate thresholds
for n in "$DISK" "$CPU" "$MEM"; do
    if [[ ! "$n" =~ ^[0-9]+$ ]]; then
        echo "Thresholds must be integers 0-100" >&2
        exit 2
    fi

    if (( 10#$n > 100 )); then
        echo "Thresholds must be integers 0-100" >&2
        exit 2
    fi
done

timestamp="$(date --iso-8601=seconds)"

# Memory utilization
mem_used="$(awk '
    /MemTotal/ { t=$2 }
    /MemAvailable/ { a=$2 }
    END {
        if (t > 0) {
            printf "%.0f", (t-a)*100/t
        } else {
            print 0
        }
    }
' /proc/meminfo)"

# CPU utilization
cpu_idle="$(top -bn1 | awk -F',' '
    /Cpu\(s\)/ {
        for (i=1; i<=NF; i++) {
            if ($i ~ /id/) {
                gsub(/[^0-9.]/, "", $i)
                print $i
                exit
            }
        }
    }
')"

cpu_used="$(awk -v idle="${cpu_idle:-100}" 'BEGIN {printf "%.0f",100-idle}')"

# Load average
load="$(awk '{print $1" "$2" "$3}' /proc/loadavg)"

# Disk utilization
disk_lines="$(df -P -x tmpfs -x devtmpfs |
    awk 'NR>1 {
        gsub("%","",$5)
        printf "%s:%s%% ",$6,$5
    }')"

# Top memory-consuming processes
top_processes="$(ps -eo comm,%mem --sort=-%mem |
    head -n 6 |
    tail -n 5 |
    tr '\n' ';')"

warnings=0
disk_warnings=()

# CPU threshold
if (( cpu_used > CPU )); then
    warnings=1
fi

# Memory threshold
if (( mem_used > MEM )); then
    warnings=1
fi

# Disk threshold
while read -r mount pct; do
    value="${pct%%%}"

    if [[ "$value" =~ ^[0-9]+$ ]] && (( value > DISK )); then
        warnings=1
        disk_warnings+=("$mount (${value}%)")
    fi
done < <(
    df -P -x tmpfs -x devtmpfs |
        awk 'NR>1 {print $6,$5}'
)

# Generate output
if [[ "$JSON" == true ]]; then
    output="$(printf \
        '{"timestamp":"%s","cpu_percent":%s,"memory_percent":%s,"load_average":"%s","disk":"%s","top_processes":"%s"}' \
        "$timestamp" "$cpu_used" "$mem_used" "$load" "$disk_lines" "$top_processes")"
else
    output="[$timestamp] CPU=${cpu_used}% MEM=${mem_used}% LOAD=${load} DISK=${disk_lines} TOP=${top_processes}"
fi

# Write log
mkdir -p "$(dirname "$LOG_FILE")"
printf '%s\n' "$output" >> "$LOG_FILE"

echo "$output"

# Rotate log at 1 MiB; keep one previous copy.
if [[ -f "$LOG_FILE" ]] && (( $(stat -c%s "$LOG_FILE") > 1048576 )); then
    mv "$LOG_FILE" "${LOG_FILE}.1"
fi

# Report warnings
if (( warnings )); then
    echo "[WARNING] One or more configured thresholds were exceeded." >&2

    if ((${#disk_warnings[@]})); then
        printf '[WARNING] Disk usage: %s\n' "${disk_warnings[*]}" >&2
    fi

    exit 1
fi

exit 0

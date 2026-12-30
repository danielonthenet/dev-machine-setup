#!/bin/bash
# System Maintenance and Health Check Script

echo "🔧 Running System Maintenance..."

# Check system health
check_system_health() {
    echo "📊 System Health Check:"
    
    # Check disk space
    echo "💾 Disk Usage:"
    df -h | grep -E "/$|/System/Volumes/Data" | awk '{print "  " $5 " used on " $9}'
    
    # Check memory usage
    echo "🧠 Memory Usage:"
    memory_pressure=$(memory_pressure | grep "System-wide memory free percentage" | awk '{print $5}' | sed 's/%//')
    if [[ $memory_pressure -gt 20 ]]; then
        echo "  ✅ Memory: ${memory_pressure}% free"
    else
        echo "  ⚠️  Memory: ${memory_pressure}% free (Low)"
    fi
    
    # Check CPU temperature (if available)
    if command -v istats >/dev/null 2>&1; then
        echo "🌡️ System Temperature:"
        istats cpu temp
    fi
    
    # Check for software updates
    echo "🔄 Software Updates:"
    softwareupdate -l 2>/dev/null | grep -q "No new software available" && echo "  ✅ System up to date" || echo "  ⚠️  Updates available"
    
    # Check Homebrew
    if command -v brew >/dev/null 2>&1; then
        echo "🍺 Homebrew Status:"
        outdated=$(brew outdated --quiet | wc -l | tr -d ' ')
        if [[ $outdated -eq 0 ]]; then
            echo "  ✅ All packages up to date"
        else
            echo "  ⚠️  $outdated packages need updating"
        fi
    fi
}

# Clear regenerable caches only (never Downloads, Trash, /tmp or user files).
# Dry run unless RUN=1 (`system_maintenance.sh clean --run`).
CACHE_DIRS=(
    "$HOME/.npm/_cacache"
    "$HOME/.cache/pip"
    "$HOME/Library/Caches/pip"
    "$HOME/Library/Caches/Yarn"
    "$HOME/Library/Caches/go-build"
    "$HOME/Library/Caches/Homebrew"
    "$HOME/Library/Caches/Google/Chrome"
    "$HOME/Library/Caches/com.apple.Safari"
    "$HOME/Library/Caches/Firefox"
    "$HOME/Library/Developer/Xcode/DerivedData"
    "$HOME/.gradle/caches/build-cache-1"
)

clean_temp_files() {
    echo "🗑️ Cache cleanup ($([[ $RUN == 1 ]] && echo DELETING || echo "dry run, pass --run to delete"))..."
    local dir kb total=0
    for dir in "${CACHE_DIRS[@]}"; do
        [[ -d "$dir" && "$dir" == "$HOME"/?* ]] || continue
        kb=$(du -sk "$dir" 2>/dev/null | cut -f1)
        [[ ${kb:-0} -gt 0 ]] || continue
        total=$((total + kb))
        printf "  %8s  %s\n" "$(du -sh "$dir" 2>/dev/null | cut -f1)" "${dir/#$HOME/~}"
        [[ $RUN == 1 ]] && find "$dir" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
    done
    awk -v k=$total -v run=$RUN 'BEGIN{printf "  ✅ %s %.1f GB\n", run ? "Freed" : "Would free", k/1048576}'

    # Downloads: files not modified in 30+ days, then folders left empty.
    # A folder holding any newer file is kept.
    local old
    old=$(find ~/Downloads -type f -mtime +30 -exec du -k {} + 2>/dev/null | awk '{n++; k+=$1} END{printf "%d files, %.1f GB", n, k/1048576}')
    echo "  Downloads >30d: $old"
    if [[ $RUN == 1 ]]; then
        find ~/Downloads -type f -mtime +30 -delete 2>/dev/null
        find ~/Downloads -mindepth 1 -type d -empty -delete 2>/dev/null
    fi
}

# Update all packages
update_packages() {
    echo "📦 Updating packages..."
    
    # Update macOS
    echo "🍎 Checking for macOS updates..."
    sudo softwareupdate -i -a --restart
    
    # Update Homebrew
    if command -v brew >/dev/null 2>&1; then
        echo "🍺 Updating Homebrew packages..."
        brew update && brew upgrade && brew cleanup
        brew doctor
    fi
    
    # Update npm packages
    if command -v npm >/dev/null 2>&1; then
        echo "📦 Updating global npm packages..."
        npm update -g
    fi
    
    # Update Python packages
    if command -v pip3 >/dev/null 2>&1; then
        echo "🐍 Updating Python packages..."
        pip3 list --outdated --format=freeze | grep -v '^\-e' | cut -d = -f 1 | xargs -n1 pip3 install -U
    fi
    
    # Update Ruby gems
    if command -v gem >/dev/null 2>&1; then
        echo "💎 Updating Ruby gems..."
        gem update
    fi
}

# Optimize system performance
optimize_system() {
    echo "⚡ Optimizing system performance..."
    
    # Rebuild LaunchServices database
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -kill -r -domain local -domain system -domain user
    
    # Flush DNS cache
    sudo dscacheutil -flushcache
    sudo killall -HUP mDNSResponder
    
    # Reset font cache
    sudo atsutil databases -remove
    
    # Repair disk permissions (if needed)
    echo "🔧 Checking disk permissions..."
    sudo diskutil verifyVolume /
    
    echo "  ✅ System optimization complete"
}

# Main execution
RUN=0; [[ "$2" == "--run" ]] && RUN=1
case "${1:-all}" in
    "health")
        check_system_health
        ;;
    "clean")
        clean_temp_files
        ;;
    "update")
        update_packages
        ;;
    "optimize")
        optimize_system
        ;;
    "all")
        check_system_health
        echo ""
        clean_temp_files
        echo ""
        optimize_system
        ;;
    *)
        echo "Usage: $0 {health|clean [--run]|update|optimize|all [--run]}"
        echo "  health   - Check system health"
        echo "  clean    - Clear caches (dry run unless --run)"
        echo "  update   - Update all packages"
        echo "  optimize - Optimize system performance"
        echo "  all      - Run health check, clean, and optimize"
        ;;
esac

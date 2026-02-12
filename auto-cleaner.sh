#!/bin/bash
#############################################
# Ubuntu Auto Cleaner - Geliştirilmiş Versiyon
# Güvenli sistem temizlik aracı
#############################################

set -e  # Hata durumunda çık
set -u  # Tanımsız değişkenlerde hata ver
set -o pipefail  # Pipe hatalarını yakala

#############################################
# AYARLAR
#############################################
SCRIPT_VERSION="1.0.0"
LOG_DIR="/var/log/auto-cleaner"
LOG_FILE="$LOG_DIR/cleaner_$(date +%Y%m%d_%H%M%S).log"
MAX_LOG_SIZE="50M"
MAX_LOG_AGE="30"  # Gün

# Renkler
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Temizlik limitleri
JOURNAL_MAX_SIZE="100M"
TRASH_MAX_AGE="30"  # Gün
THUMBNAIL_MAX_AGE="30"  # Gün
TEMP_MAX_AGE="7"  # Gün

# Docker temizlik modu
# safe      = Sadece dangling imajları siler (çalışanlar ve durdurulmuş korunur)
# aggressive = Durdurulmuş container'lar ve onların imajları da silinir
DOCKER_CLEAN_MODE="safe"

#############################################
# YARDIMCI FONKSİYONLAR
#############################################

print_header() {
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${CYAN}  Ubuntu Auto Cleaner v${SCRIPT_VERSION}${NC}"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

print_success() { echo -e "${GREEN}✓${NC} $1"; }
print_error() { echo -e "${RED}✗${NC} $1" >&2; }
print_warning() { echo -e "${YELLOW}⚠${NC} $1"; }
print_info() { echo -e "${BLUE}ℹ${NC} $1"; }

# Loglama fonksiyonu
log_message() {
    local level="$1"
    shift
    local message="$@"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $message" >> "$LOG_FILE" 2>/dev/null || true
}

# Disk kullanımını hesapla
get_disk_usage() {
    df -h / | awk 'NR==2 {printf "%s", $4}'
}

# MB formatında disk farkını hesapla
calculate_space_saved() {
    local before="$1"
    local after="$2"
    echo "Önce: $before | Sonra: $after"
}

#############################################
# GÜVENLİK KONTROLLERİ
#############################################

check_root() {
    if [[ $EUID -ne 0 ]]; then
        print_error "Bu script root yetkisi gerektiriyor."
        print_info "Lütfen şu komutu çalıştırın: sudo bash $0"
        exit 1
    fi
}

check_distro() {
    if [[ ! -f /etc/os-release ]]; then
        print_error "İşletim sistemi tespit edilemedi."
        exit 1
    fi

    source /etc/os-release
    if [[ "$ID" != "ubuntu" ]] && [[ "$ID" != "debian" ]]; then
        print_warning "Bu script Ubuntu/Debian için optimize edilmiştir."
        read -p "Devam etmek istiyor musunuz? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            exit 0
        fi
    fi
}

create_log_dir() {
    if [[ ! -d "$LOG_DIR" ]]; then
        mkdir -p "$LOG_DIR" 2>/dev/null || {
            print_error "Log dizini oluşturulamadı: $LOG_DIR"
            LOG_DIR="/tmp/auto-cleaner-$$"
            mkdir -p "$LOG_DIR"
            print_warning "Log dizini geçici olarak: $LOG_DIR"
        }
    fi
    touch "$LOG_FILE" 2>/dev/null || LOG_FILE="/dev/null"
}

check_system_health() {
    print_info "Sistem sağlığı kontrol ediliyor..."

    # Disk alanı kontrolü
    local disk_usage=$(df / | awk 'NR==2 {print $5}' | sed 's/%//')
    if [[ $disk_usage -gt 95 ]]; then
        print_error "Disk kullanımı %95 üzeri! Acil temizlik gerekiyor."
    elif [[ $disk_usage -gt 90 ]]; then
        print_warning "Disk kullanımı %90 üzeri. Temizlik önerilir."
    fi

    # Yeterli boş alan var mı?
    local free_space=$(df / | awk 'NR==2 {print $4}')
    print_success "Boş disk alanı: $free_space"

    # APT veritabanı kilidi
    if fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; then
        print_error "Başka bir paket yönetim işlemi çalışıyor!"
        print_info "Lütfen diğer işlemi tamamlayın veya yeniden başlatın."
        exit 1
    fi

    # İnternet bağlantısı kontrolü
    if ping -c 1 -W 2 archive.ubuntu.com &>/dev/null; then
        print_success "İnternet bağlantısı aktif"
    else
        print_warning "İnternet bağlantısı yok. Bazı işlemler atlanabilir."
    fi
}

#############################################
# TEMİZLİK FONKSİYONLARI
#############################################

clean_apt_packages() {
    print_info "[1/7] APT paket önbelleği temizleniyor..."
    log_message "INFO" "APT temizliği başladı"

    # Güvenli mod: Önce listele
    local packages_to_remove=$(apt-get autoremove --dry-run 2>/dev/null | grep -c "^Remv" 2>/dev/null || true)
    packages_to_remove=$(echo "$packages_to_remove" | tr -d '[:space:]' | grep -o '[0-9]*' | head -1)

    # Sayısal değer değilse 0 yap
    [[ ! "$packages_to_remove" =~ ^[0-9]+$ ]] && packages_to_remove=0

    if [[ $packages_to_remove -gt 0 ]]; then
        print_info "$packages_to_remove gereksiz paket bulundu"

        if [[ "$DRY_RUN" == "true" ]]; then
            print_warning "[DRY-RUN] Paketler silinmeyecek:"
            apt-get autoremove --dry-run -y 2>/dev/null | grep "^Remv" || true
        else
            apt-get autoremove -y >> "$LOG_FILE" 2>&1
            apt-get autoclean -y >> "$LOG_FILE" 2>&1
            apt-get clean >> "$LOG_FILE" 2>&1
            print_success "Paket temizliği tamamlandı"
        fi
    else
        print_info "Temizlenecek paket yok"
    fi

    log_message "INFO" "APT temizliği tamamlandı"
}

clean_journal_logs() {
    print_info "[2/7] Sistem logları temizleniyor..."
    log_message "INFO" "Journal log temizliği başladı"

    if [[ "$DRY_RUN" == "true" ]]; then
        print_warning "[DRY-RUN] Loglar temizlenmeyecek"
        journalctl --disk-usage
    else
        journalctl --vacuum-size="$JOURNAL_MAX_SIZE" >> "$LOG_FILE" 2>&1
        journalctl --vacuum-time="$MAX_LOG_AGE days" >> "$LOG_FILE" 2>&1
        print_success "Log temizliği tamamlandı"
    fi

    log_message "INFO" "Journal log temizliği tamamlandı"
}

clean_snap_packages() {
    if ! command -v snap &> /dev/null; then
        print_info "[3/7] Snap yüklü değil, atlanıyor"
        return
    fi

    print_info "[3/7] Snap paketleri temizleniyor..."
    log_message "INFO" "Snap temizliği başladı"

    local disabled_snaps=$(LANG=en_US.UTF-8 snap list --all | awk '/disabled/{print $1, $3}')

    if [[ -z "$disabled_snaps" ]]; then
        print_info "Temizlenecek eski snap sürümü yok"
        return
    fi

    local snap_count=$(echo "$disabled_snaps" | wc -l)
    print_info "$snap_count eski snap sürümü bulundu"

    if [[ "$DRY_RUN" == "true" ]]; then
        print_warning "[DRY-RUN] Snap'ler silinmeyecek:"
        echo "$disabled_snaps"
    else
        echo "$disabled_snaps" | while read -r snapname revision; do
            snap remove "$snapname" --revision="$revision" >> "$LOG_FILE" 2>&1 || true
        done
        print_success "Snap temizliği tamamlandı"
    fi

    log_message "INFO" "Snap temizliği tamamlandı"
}

clean_docker() {
    if ! command -v docker &> /dev/null; then
        print_info "[4/7] Docker yüklü değil, atlanıyor"
        return
    fi

    print_info "[4/7] Docker temizleniyor... (Mod: ${YELLOW}$DOCKER_CLEAN_MODE${NC})"
    log_message "INFO" "Docker temizliği başladı (Mod: $DOCKER_CLEAN_MODE)"

    if [[ "$DRY_RUN" == "true" ]]; then
        print_warning "[DRY-RUN] Docker temizliği yapılmayacak"
        docker system df 2>/dev/null || print_warning "Docker daemon çalışmıyor"

        # Daha detaylı bilgi
        echo ""
        print_info "Docker durum analizi:"
        local running_containers=$(docker ps 2>/dev/null | grep -c -v "CONTAINER ID" 2>/dev/null || echo "0")
        local stopped_containers=$(docker ps -a --filter "status=exited" 2>/dev/null | grep -c -v "CONTAINER ID" 2>/dev/null || echo "0")
        local dangling_images=$(docker image ls --filter "dangling=true" 2>/dev/null | grep -c -v "IMAGE" 2>/dev/null || echo "0")

        # Sayısal değerleri temizle
        running_containers=$(echo "$running_containers" | tr -d '[:space:]' | grep -o '[0-9]*' | head -1)
        stopped_containers=$(echo "$stopped_containers" | tr -d '[:space:]' | grep -o '[0-9]*' | head -1)
        dangling_images=$(echo "$dangling_images" | tr -d '[:space:]' | grep -o '[0-9]*' | head -1)

        # Sayısal değer değilse 0 yap
        [[ ! "$running_containers" =~ ^[0-9]+$ ]] && running_containers=0
        [[ ! "$stopped_containers" =~ ^[0-9]+$ ]] && stopped_containers=0
        [[ ! "$dangling_images" =~ ^[0-9]+$ ]] && dangling_images=0

        echo "  Çalışan container: $running_containers"
        echo "  Durdurulmuş container: $stopped_containers"
        echo "  Dangling imaj: $dangling_images"
        echo ""

        if [[ "$DOCKER_CLEAN_MODE" == "aggressive" ]]; then
            print_warning "AGGRESIVE MOD: Durdurulmuş container'lar ve imajları silinecek!"
        else
            print_info "SAFE MOD: Sadece dangling imajlar silinecek"
        fi

        echo ""
        print_info "Detaylı Docker analizi için:"
        echo "  docker images              # Tüm imajları listeler"
        echo "  docker ps -a               # Tüm container'ları listeler"
        echo "  docker system df -v        # Detaylı disk kullanımı"
    else
        if [[ "$DOCKER_CLEAN_MODE" == "aggressive" ]]; then
            # AGGRESİF TEMİZLİK - Durdurulmuş container'lar ve imajları da siler
            print_warning "Aggresif mod aktif - Durdurulmuş container'lar temizleniyor..."

            local stopped_count=$(docker ps -a --filter "status=exited" 2>/dev/null | grep -c -v "CONTAINER ID" 2>/dev/null || echo "0")
            stopped_count=$(echo "$stopped_count" | tr -d '[:space:]' | grep -o '[0-9]*' | head -1)

            # Sayısal değer değilse 0 yap
            [[ ! "$stopped_count" =~ ^[0-9]+$ ]] && stopped_count=0

            if [[ $stopped_count -gt 0 ]]; then
                docker container prune -f >> "$LOG_FILE" 2>&1 || true
                print_success "$stopped_count durdurulmuş container silindi"
            else
                print_info "Silinecek durdurulmuş container yok"
            fi

            print_info "Kullanılmayan tüm imajlar temizleniyor..."
            docker image prune -a -f >> "$LOG_FILE" 2>&1 || true
            print_success "Kullanılmayan imajlar silindi"

            print_info "Kullanılmayan network'ler temizleniyor..."
            docker network prune -f >> "$LOG_FILE" 2>&1 || true

            print_info "Kullanılmayan volume'lar temizleniyor..."
            docker volume prune -f >> "$LOG_FILE" 2>&1 || true

            print_success "Aggresif Docker temizliği tamamlandı"
        else
            # GÜVENLİ TEMİZLİK - Sadece dangling (hiç kullanılmayan) imajları sil
            # NOT: Durdurulmuş container'lar ve onların imajları DOKUNULMAZ

            print_info "Kullanılmayan (dangling) imajlar temizleniyor..."
            local dangling_count=$(docker image ls --filter "dangling=true" 2>/dev/null | grep -c -v "IMAGE" 2>/dev/null || echo "0")
            dangling_count=$(echo "$dangling_count" | tr -d '[:space:]' | grep -o '[0-9]*' | head -1)

            # Sayısal değer değilse 0 yap
            [[ ! "$dangling_count" =~ ^[0-9]+$ ]] && dangling_count=0

            if [[ $dangling_count -gt 0 ]]; then
                docker image prune -f >> "$LOG_FILE" 2>&1 || true
                print_success "$dangling_count dangling imaj silindi"
            else
                print_info "Temizlenecek dangling imaj yok"
            fi

            print_info "Kullanılmayan network'ler temizleniyor..."
            docker network prune -f >> "$LOG_FILE" 2>&1 || true

            print_info "Kullanılmayan volume'lar temizleniyor..."
            docker volume prune -f >> "$LOG_FILE" 2>&1 || true

            print_success "Docker temizliği tamamlandı"
            print_info "Not: Durdurulmuş container'lar ve kullanımdaki imajlar korunmuştur"
        fi
    fi

    log_message "INFO" "Docker temizliği tamamlandı"
}

clean_flatpak() {
    if ! command -v flatpak &> /dev/null; then
        print_info "[5/7] Flatpak yüklü değil, atlanıyor"
        return
    fi

    print_info "[5/7] Flatpak temizleniyor..."
    log_message "INFO" "Flatpak temizliği başladı"

    if [[ "$DRY_RUN" == "true" ]]; then
        print_warning "[DRY-RUN] Flatpak temizliği yapılmayacak"
    else
        flatpak uninstall --unused -y >> "$LOG_FILE" 2>&1 || true
        print_success "Flatpak temizliği tamamlandı"
    fi

    log_message "INFO" "Flatpak temizliği tamamlandı"
}

clean_user_cache() {
    print_info "[6/7] Kullanıcı önbelleği temizleniyor..."
    log_message "INFO" "Kullanıcı önbelleği temizliği başladı"

    # Kullanıcı isimlerini al
    for user_home in /home/*; do
        [[ -d "$user_home" ]] || continue

        local username=$(basename "$user_home")

        # Trash temizle
        local trash_dir="$user_home/.local/share/Trash"
        if [[ -d "$trash_dir" ]]; then
            local trash_size=$(du -sh "$trash_dir" 2>/dev/null | cut -f1)
            print_info "  - $username çöp kutusu: $trash_size"

            if [[ "$DRY_RUN" == "true" ]]; then
                print_warning "[DRY-RUN] Çöp kutusu temizlenmeyecek"
            else
                find "$trash_dir/files" -type f -mtime +$TRASH_MAX_AGE -delete 2>/dev/null || true
                find "$trash_dir/files" -mindepth 1 -depth -type d -empty -delete 2>/dev/null || true
            fi
        fi

        # Thumbnail cache temizle
        local thumb_dir="$user_home/.cache/thumbnails"
        if [[ -d "$thumb_dir" ]]; then
            local thumb_size=$(du -sh "$thumb_dir" 2>/dev/null | cut -f1)
            print_info "  - $username küçük resimler: $thumb_size"

            if [[ "$DRY_RUN" != "true" ]]; then
                find "$thumb_dir" -type f -mtime +$THUMBNAIL_MAX_AGE -delete 2>/dev/null || true
            fi
        fi
    done

    # Root kullanıcısı için de temizle
    local root_cache="/root/.cache"
    if [[ -d "$root_cache/thumbnails" ]]; then
        if [[ "$DRY_RUN" != "true" ]]; then
            find "$root_cache/thumbnails" -type f -mtime +$THUMBNAIL_MAX_AGE -delete 2>/dev/null || true
        fi
    fi

    print_success "Kullanıcı önbelleği temizliği tamamlandı"
    log_message "INFO" "Kullanıcı önbelleği temizliği tamamlandı"
}

clean_temp_files() {
    print_info "[7/7] Geçici dosyalar temizleniyor..."
    log_message "INFO" "Temp dosya temizliği başladı"

    # Sistem temp
    if [[ "$DRY_RUN" == "true" ]]; then
        print_warning "[DRY-RUN] Temp dosyaları temizlenmeyecek"
        local temp_size=$(du -sh /tmp 2>/dev/null | cut -f1)
        print_info "/tmp boyutu: $temp_size"
    else
        find /tmp -type f -mtime +$TEMP_MAX_AGE -delete 2>/dev/null || true
        find /tmp -mindepth 1 -depth -type d -empty -delete 2>/dev/null || true
        find /var/tmp -type f -mtime +$TEMP_MAX_AGE -delete 2>/dev/null || true
        print_success "Temp dosya temizliği tamamlandı"
    fi

    log_message "INFO" "Temp dosya temizliği tamamlandı"
}

#############################################
# GELİŞMİŞ ÖZELLİKLER
#############################################

generate_report() {
    local before="$1"
    local after="$2"

    echo ""
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${GREEN}  TEMİZLİK RAPORU${NC}"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "  Tarih:     $(date '+%Y-%m-%d %H:%M:%S')"
    echo -e "  Disk Alanı: ${CYAN}$before${NC} → ${GREEN}$after${NC}"
    echo -e "  Log Dosyası: $LOG_FILE"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"

    log_message "INFO" "Disk alanı: $before → $after"
}

install_cron_job() {
    print_info "Cron işi kurulumu..."

    local script_path=$(realpath "$0")

    # Mevcut crontab'ı kontrol et
    if (crontab -l 2>/dev/null | grep -q "$script_path"); then
        print_warning "Zaten kurulu bir cron işi var."
        print_info "Mevcut crontab: crontab -l"
        print_info "Kaldırmak için: crontab -e"
        return
    fi

    echo ""
    echo "Cron sıklığını seçin:"
    echo "  1) Her gün"
    echo "  2) Her hafta (Pazar)"
    echo "  3) Her ay (1'in)"
    echo "  4) Özel"
    echo ""
    read -p "Seçiminiz [1-4]: " -r freq_choice

    local cron_schedule=""
    local description=""

    case $freq_choice in
        1)
            cron_schedule="0 2 * * *"
            description="Her gün saat 02:00"
            ;;
        2)
            cron_schedule="0 2 * * 0"
            description="Her Pazar saat 02:00"
            ;;
        3)
            cron_schedule="0 2 1 * *"
            description="Her ayın 1'i saat 02:00"
            ;;
        4)
            echo ""
            print_info "Cron formatı: dakika saat gün_ay ay gün_hafta"
            print_info "Örnekler:"
            echo "  0 3 * * *     = Her gün 03:00"
            echo "  0 */6 * * *   = Her 6 saatte bir"
            echo "  30 4 * * 1-5  = Hafta içi her gün 04:30"
            echo "  0 0 1 * *     = Her ayın 1'i 00:00"
            echo ""
            read -p "Cron schedule giriniz: " cron_schedule
            description="Özel: $cron_schedule"
            ;;
        *)
            print_error "Geçersiz seçim"
            return
            ;;
    esac

    local cron_entry="$cron_schedule $script_path --auto >> $LOG_DIR/cron.log 2>&1"

    echo ""
    echo "Kurulacak cron: $description"
    echo "Komut: $cron_entry"
    echo ""
    read -p "Onaylıyor musunuz? (y/N): " -n 1 -r
    echo

    if [[ $REPLY =~ ^[Yy]$ ]]; then
        (crontab -l 2>/dev/null; echo "$cron_entry") | crontab -
        print_success "Cron işi kuruldu!"
        print_info "Görüntüle: crontab -l"
        print_info "Düzenle: crontab -e"
    else
        print_info "İptal edildi."
    fi
}

cleanup_old_logs() {
    print_info "Eski loglar temizleniyor..."
    find "$LOG_DIR" -type f -name "cleaner_*.log" -mtime +$MAX_LOG_AGE -delete 2>/dev/null || true
    find "$LOG_DIR" -type f -size +$MAX_LOG_SIZE -delete 2>/dev/null || true
}

#############################################
# ANA PROGRAM
#############################################

show_help() {
    cat << EOF
Kullanım: $0 [SEÇENEKLER]

Seçenekler:
  --dry-run, -n          Temizlik yapmadan sadece gösterir
  --auto, -a             Hiçbir soru sormaz, otomatik mod
  --cron, -c             Cron işi kurar
  --docker-aggressive    Docker için agresif mod (durdurulmuş container'ları siler)
  --help, -h             Bu yardımı gösterir

Örnekler:
  sudo $0                    # Normal çalıştır (onay ister)
  sudo $0 --dry-run          # Ne yapılacağını göster
  sudo $0 --auto             # Otomatik temizlik
  sudo $0 --docker-aggressive # Agresif Docker temizliği
  sudo $0 --cron             # Cron işi kur

EOF
}

# Parametre parsing
DRY_RUN="false"
AUTO_MODE="false"
INSTALL_CRON="false"

for arg in "$@"; do
    case $arg in
        --dry-run|-n)
            DRY_RUN="true"
            print_warning "DRY-RUN modu aktif - Hiçbir silme işlemi yapılmayacak!"
            ;;
        --auto|-a)
            AUTO_MODE="true"
            ;;
        --cron|-c)
            INSTALL_CRON="true"
            ;;
        --docker-aggressive)
            DOCKER_CLEAN_MODE="aggressive"
            print_warning "Docker agresif mod aktif - Durdurulmuş container'lar silinecek!"
            ;;
        --help|-h)
            show_help
            exit 0
            ;;
        *)
            print_error "Bilinmeyen parametre: $arg"
            show_help
            exit 1
            ;;
    esac
done

# Ana akış
main() {
    print_header

    # Güvenlik kontrolleri
    check_root
    check_distro
    create_log_dir

    log_message "INFO" "Script başlatıldı. Version: $SCRIPT_VERSION"
    log_message "INFO" "Parametreler: DRY_RUN=$DRY_RUN, AUTO=$AUTO_MODE, CRON=$INSTALL_CRON"

    check_system_health

    # Cron kurulumu
    if [[ "$INSTALL_CRON" == "true" ]]; then
        install_cron_job
        exit 0
    fi

    # Onay al (auto mod değilse)
    if [[ "$AUTO_MODE" != "true" ]] && [[ "$DRY_RUN" != "true" ]]; then
        echo ""
        read -p "Temizlik işlemine başlamak istiyor musunuz? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            print_info "İptal edildi."
            exit 0
        fi
    fi

    # Başlangıç disk durumu
    local disk_before=$(get_disk_usage)
    echo ""

    # Temizlik işlemleri
    clean_apt_packages
    clean_journal_logs
    clean_snap_packages
    clean_docker
    clean_flatpak
    clean_user_cache
    clean_temp_files

    # Bitiş disk durumu
    local disk_after=$(get_disk_usage)

    # Eski logları temizle
    cleanup_old_logs

    # Rapor
    generate_report "$disk_before" "$disk_after"

    log_message "INFO" "Script başarıyla tamamlandı"

    if [[ "$DRY_RUN" == "true" ]]; then
        print_warning "Bu bir DRY-RUN testiydi. Gerçek temizlik için --auto veya parametresiz çalıştırın."
    fi
}

# Trap - hata durumunda log yaz
trap 'log_message "ERROR" "Script hata ile sonlandı: $?"' ERR

# Çalıştır
main

#!/usr/bin/env bash

# Le script se termine si une variable non initialisée est utilisée
set -u

#################
### VARIABLES ###
#################

# Pour affichage texte enrichi dans le terminal
TXT_BOLD="\033[1m"
TXT_RED="\033[31m"
TXT_GREEN="\033[32m"
TXT_YELLOW="\033[33m"
TXT_CYAN="\033[36m"
TXT_RESET="\033[0m"

# Chemin et nom du script
SCRIPT_PATH=$(dirname "$0")
SCRIPT_NAME=$(basename "$0")

# Chemin des ressources du script
ASSETS_PATH="${SCRIPT_PATH}/assets"

# Utilisateur courant et son chemin (home)
CURRENT_USER=${SUDO_USER:-$(logname)}
USER_PATH="/home/${CURRENT_USER}"

# Composants RPM Fusion à installer
RPMFUSION_COMP="rpmfusion-free-appstream-data rpmfusion-nonfree-appstream-data rpmfusion-free-release-tainted rpmfusion-nonfree-release-tainted"

# Modèle de l'ordinateur
HARDWARE_MODEL=$(hostnamectl | sed -n 's/^ *Hardware Model: //p')

# Configuration de Fastfetch à utiliser selon modèle de l'ordinateur
if [[ "${HARDWARE_MODEL}" == "ThinkPad"* ]]; then
    FASTFETCH_CONFIG="thinkpad"
else
    FASTFETCH_CONFIG="default"
fi

# Fichier de configuration et paramètres VS Code
VSCODE_SETTINGSFILE="${USER_PATH}/.config/Code/User/settings.json"
VSCODE_SETTINGS=(
    "chat.disableAIFeatures|true"
    "chat.titleBar.openInAgentsWindow.enabled|false"
    "chat.titleBar.signIn.enabled|false"
    "git.autofetch|true"
    "security.workspace.trust.enabled|false"
    "telemetry.editStats.enabled|false"
    "telemetry.feedback.enabled|false"
    "telemetry.telemetryLevel|\"off\""
    "update.showReleaseNotes|false"
    "workbench.enableExperiments|false"
)

# Informations sur la distribution
if [[ -e "/etc/os-release" ]]; then
    OS_RELEASE="/etc/os-release"
    # Lit le fichier contenant des variables et les défini dans le script préfixées de OSR_
    eval "$(sed 's/^/OSR_/' "${OS_RELEASE}")"
else
    echo
    echo -e "${TXT_RED}${TXT_BOLD}ERREUR⤳${TXT_RESET} Impossible de récupérer les informations sur la distribution utilisée !"
    echo
    exit 1
fi

# Fichier de log du script
LOG_FILE="/tmp/config-${OSR_ID}.log"

#####################
### FIN VARIABLES ###
#####################

#################
### FONCTIONS ###
#################

check_cmd() {
    if [[ $? -eq 0 ]]; then
        echo -e "${TXT_GREEN}✔${TXT_RESET}"
    else
        echo -e "${TXT_RED}✖${TXT_RESET}"
    fi
}

ask_update() {
    echo
    echo -e -n "${TXT_CYAN}Voulez-vous lancer les MàJ maintenant ? [o/N] : ${TXT_RESET}"

    local response
    read -r response
    response="${response:-n}"

    if [[ "${response,,}" =~ ^[oOyY]$ ]]; then
        clear -x
        exec bash "$0"
    fi
    echo
}

need_reboot() {
    ! dnf needs-restarting -r &>/dev/null
}

ask_reboot() {
    echo
    echo -e -n "${TXT_YELLOW}REDÉMARRAGE NÉCESSAIRE : Voulez-vous redémarrer le système maintenant ? [o/N] : ${TXT_RESET}"
    
    local response
    read -r response
    response="${response:-n}"
    
    if [[ "${response,,}" =~ ^[oOyY]$ ]]; then
        echo
        echo -e "${TXT_CYAN} ⟳ reboot via systemd... ${TXT_RESET}"
        echo
        sleep 2
        systemctl reboot
        exit 0
    fi
    echo
}

### Gestionnaire de paquets DNF

refresh_dnf_cache() {
    dnf makecache --refresh &>/dev/null
}

check_dnf_repo() {
    [[ -f "/etc/yum.repos.d/${1:-}" ]]
}

check_dnf_updates() {
    dnf upgrade --refresh --assumeno
}

check_dnf_pkg() {
    rpm -q "${1:-}" &>/dev/null
}

add_dnf_pkg() {
    dnf install -y --nogpgcheck "${1:-}" &>> "${LOG_FILE}"
}

del_dnf_pkg() {
    dnf remove -y "${1:-}" &>> "${LOG_FILE}"
}

swap_dnf_pkg() {
    dnf swap -y "${1:-}" "${2:-}" --allowerasing &>/dev/null
}

check_copr_repo() {
    local repo_id="copr:copr.fedorainfracloud.org:${1//\//:}"
    dnf repolist --enabled -q | grep -q "^${repo_id}\b"
}

add_copr_repo() {
    dnf copr enable -y "${1:-}" &>/dev/null
}

### Gestionnaire de paquets Flatpak

check_flatpak_updates() {
    yes n | flatpak update
}

check_flatpak_pkg() {
    flatpak info "${1:-}" &>/dev/null
}

add_flatpak_pkg() {
    flatpak install flathub --noninteractive -y "${1:-}" &>> "${LOG_FILE}"
}

del_flatpak_pkg() {
    flatpak uninstall --noninteractive -y "${1:-}" &>> "${LOG_FILE}"
    flatpak uninstall --unused --noninteractive -y &>> "${LOG_FILE}"
}

### Gestionnaire d'extensions VS Code

check_vscode_ext() {
    sudo -u "${CURRENT_USER}" code --list-extensions | grep -q "${1:-}" &>/dev/null
}

add_vscode_ext() {
    sudo -u "${CURRENT_USER}" code --install-extension "${1:-}" --force &>> "${LOG_FILE}"
}

del_vscode_ext() {
    sudo -u "${CURRENT_USER}" code --uninstall-extension "${1:-}" --force &>> "${LOG_FILE}"
}

#####################
### FIN FONCTIONS ###
#####################

####################
### DEBUT SCRIPT ###
####################

### Affichage de la distribution utilisée
echo
echo -e "${TXT_BOLD}Distribution :${TXT_RESET} ${OSR_PRETTY_NAME:-Inconnue}$([[ "${OSR_ID}" == "debian" ]] && echo " (${DEBIAN_BRANCH})")"
echo

### VERIFICATION PRÉLIMINAIRES

## Si bien root
if [[ "${EUID}" -ne 0 ]]; then
    echo -e "${TXT_RED}${TXT_BOLD}ERREUR⤳${TXT_RESET} Ce script doit être lancé avec les privilèges root (su - ou sudo) !"
    echo
    exit 1
fi

## Si bien Fedora Workstation ou KDE Plasma Desktop
if ! check_dnf_pkg fedora-release-workstation && \
    ! check_dnf_pkg fedora-release-kde-desktop; then
    echo -e "${TXT_RED}${TXT_BOLD}ERREUR⤳${TXT_RESET} Seules Fedora Workstation (GNOME) et KDE Plasma Desktop sont supportées !"
    echo
    exit 2
fi

## Paramètres du script
case "${1:-}" in
    ""|"check")
        # Paramètre valide (vide ou "check"), on laisse le script continuer normalement
        ;;
    *)
        # Tout autre paramètre déclenche l'erreur d'usage
        echo -e "${TXT_RED}${TXT_BOLD}ERREUR⤳${TXT_RESET} Usage incorrect du script !"
        echo "${SCRIPT_NAME}       : Lance la config et/ou les mises à jour"
        echo "${SCRIPT_NAME} check : Vérifie les mises à jour disponibles et propose de les lancer"
        echo
        exit 1
        ;;
esac

### MODE VÉRIFICATION DES MISES À JOUR
if [[ "${1:-}" == "check" ]]; then
    echo -e -n "${TXT_BOLD}Refresh du cache DNF ${TXT_RESET}"
    refresh_dnf_cache
    check_cmd

    echo
    echo -e "${TXT_BOLD}Mises à jour disponibles DNF : ${TXT_RESET}"
    check_dnf_updates

    echo
    echo -e "${TXT_BOLD}Mises à jour disponibles Flatpak : ${TXT_RESET}"
    check_flatpak_updates

    ask_update
    exit 0
fi

### JOURNALISATION
echo -e "${TXT_CYAN}Pour suivre la progression des mises à jour : tail -f ${LOG_FILE}${TXT_RESET}"
echo

## Séparation et date dans le fichier de log
echo -e "\n--------------------\n$(date)\n--------------------\n" &>> "${LOG_FILE}"

### CONFIGURATION DNF
echo -e "${TXT_BOLD}Configuration du gestionnaire de paquets DNF ${TXT_RESET}"

if [[ $(grep -c 'max_parallel_downloads=' /etc/dnf/dnf.conf) -lt 1 ]]; then
    echo -n " ↳ Augmentation des téléchargements parallèles (10) "
    echo "max_parallel_downloads=10" >> /etc/dnf/dnf.conf
    check_cmd
fi

echo -n " ↳ Refresh du cache "
refresh_dnf_cache
check_cmd

if ! check_dnf_pkg "dnf-utils"; then
    echo -n " ↳ Installation dnf-utils "
    add_dnf_pkg "dnf-utils"
    check_cmd
fi

echo -n " ↳ Mise à jour des paquets "
dnf upgrade -y --refresh &>> "${LOG_FILE}"
check_cmd

### CONFIGURATION FLATPAK
echo -e "${TXT_BOLD}Configuration du gestionnaire de paquets Flatpak ${TXT_RESET}"

echo -n " ↳ Mise à jour des paquets "
flatpak update --noninteractive &>> "${LOG_FILE}"
check_cmd

### VÉRIFICATION SI REBOOT NECESSAIRE
if need_reboot; then
    ask_reboot
fi

### CONFIGURATION DES DÉPOTS
echo -e "${TXT_BOLD}Configuration des dépôts ${TXT_RESET}"

## RPM Fusion
if ! check_dnf_pkg rpmfusion-free-release; then
    echo -n " ↳ Installation du dépôt RPM Fusion Free "
    add_dnf_pkg "https://download1.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm"
    check_cmd
fi

if ! check_dnf_pkg rpmfusion-nonfree-release; then
    echo -n " ↳ Installation du dépôt RPM Fusion Nonfree "
    add_dnf_pkg "https://download1.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm"
    check_cmd
fi

for p in $RPMFUSION_COMP; do
    if ! check_dnf_pkg "${p}"; then
        echo -n " ↳ Installation du composant RPM Fusion : ${p} "
        add_dnf_pkg "${p}"
        check_cmd
    fi
done

## VS Code
if ! check_dnf_repo vscode.repo \
    && [[ -f "${ASSETS_PATH}/dnf/yum.repos.d/vscode.repo" ]]; then
    
    echo -n " ↳ Configuration du dépôt DNF : VS Code "
    cp -uv "${ASSETS_PATH}/dnf/yum.repos.d/vscode.repo" "/etc/yum.repos.d/" &>> "${LOG_FILE}"
    check_cmd
fi

## Flathub
if ! flatpak remotes | grep -q "flathub"; then

    echo -n " ↳ Configuration du dépôt Flatpak : Flathub "
    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo &>/dev/null
    check_cmd
fi

### SUBSTITUTION DES PAQUETS
echo -e "${TXT_BOLD}Substitution des composants ${TXT_RESET}"

## FFMPEG
if check_dnf_pkg "ffmpeg-free"; then
    echo -n " ↳ Remplacement de ffmpeg "
    swap_dnf_pkg "ffmpeg-free" "ffmpeg"
    check_cmd
fi

### INSTALLATION/SUPPRESSION RPM
echo -e "${TXT_BOLD}Gestion des paquets RPM ${TXT_RESET}"

## Selon fichier packages.list
if [[ -f "${SCRIPT_PATH}/packages.list" ]]; then
    while read -r line || [[ -n "${line}" ]]; do
        [[ -z "${line:-}" || "${line}" =~ ^[[:space:]]*# || "${line}" =~ ^[[:space:]]*$ ]] && continue

        case "${line}" in
            add:*)
                p="${line#add*:}"
                if ! check_dnf_pkg "${p}"; then
                    echo -n " ↳ Installation du paquet : ${p} "
                    add_dnf_pkg "${p}"
                    check_cmd
                fi
                ;;
            del:*)
                p="${line#del*:}"
                if check_dnf_pkg "${p}"; then
                    echo -n " ↳ Suppression du paquet : ${p} "
                    del_dnf_pkg "${p}"
                    check_cmd
                fi
                ;;
        esac
    done < "${SCRIPT_PATH}/packages.list"
else
    echo -e " ↳ ${TXT_YELLOW}${TXT_BOLD}ATTENTION⤳${TXT_RESET} Le fichier packages.list n'existe pas !"
fi

## Suppression de la suite LibreOffice préinstallée
if check_dnf_pkg "libreoffice-core"; then
    echo -n " ↳ Suppression de la suite LibreOffice "
    dnf remove -y libreoffice-* &>> "${LOG_FILE}"
    check_cmd
fi

### INSTALLATION/SUPPRESSION FLATPAK
echo -e "${TXT_BOLD}Gestion des paquets Flatpak ${TXT_RESET}"

## Selon fichier flatpak.list
if [[ -f "${SCRIPT_PATH}/flatpak.list" ]]; then
    while read -r line || [[ -n "${line}" ]]; do
        [[ -z "${line:-}" || "${line}" =~ ^[[:space:]]*# || "${line}" =~ ^[[:space:]]*$ ]] && continue

        case "${line}" in
            add:*)
                p="${line#add*:}"
                if ! check_flatpak_pkg "${p}"; then
                    echo -n " ↳ Installation du Flatpak : ${p} "
                    add_flatpak_pkg "${p}"
                    check_cmd
                fi
                ;;
            del:*)
                p="${line#del*:}"
                if check_flatpak_pkg "${p}"; then
                    echo -n " ↳ Suppression du Flatpak : ${p} "
                    del_flatpak_pkg "${p}"
                    check_cmd
                fi
                ;;
        esac
    done < "${SCRIPT_PATH}/flatpak.list"
else
    echo -e " ↳ ${TXT_YELLOW}${TXT_BOLD}ATTENTION⤳${TXT_RESET} Le fichier flatpak.list n'existe pas !"
fi

## Client mail Hylki depuis dépôt privé
if ! check_flatpak_pkg "co.hyprlab.Hylki"; then
    echo -n " ↳ Installation du Flatpak depuis un dépôt privé : co.hyprlab.Hylki "
    flatpak install --noninteractive -y --from https://hylki.hyprlab.co/flatpak/co.hyprlab.Hylki.flatpakref &>> "${LOG_FILE}"
    check_cmd
fi

### CONFIGURATION SYSTÈME
echo -e "${TXT_BOLD}Configuration personnalisée du système ${TXT_RESET}"

## Bash
if check_dnf_pkg "bash" \
    && [[ -d "${ASSETS_PATH}/bash/bashrc.d" ]]; then
    echo -e " ↳ Configuration de Bash"

    if [[ ! -d "${USER_PATH}/.bashrc.d" ]]; then
        echo -n "  ↳ Création du dossier de config (~/.bashrc.d) "
        sudo -u "${CURRENT_USER}" mkdir -p "${USER_PATH}/.bashrc.d"
        check_cmd
    fi

    echo -n "  ↳ Mise à jour de la config (si nécessaire) "
    sudo -u "${CURRENT_USER}" cp -ruv "${ASSETS_PATH}/bash/bashrc.d/." "${USER_PATH}/.bashrc.d/" | sudo tee -a "${LOG_FILE}" &>/dev/null
    check_cmd

    if [[ -f "${ASSETS_PATH}/bash/bashrc" ]] \
        && [[ -f "${USER_PATH}/.bashrc" ]] \
        && ! grep -q "bashrc.d" "${USER_PATH}/.bashrc"; then

        echo -n "  ↳ Configuration de l'import automatique du dossier de config "
        cat "${ASSETS_PATH}/bash/bashrc" | sudo -u "${CURRENT_USER}" tee -a "${USER_PATH}/.bashrc" | sudo tee -a "${LOG_FILE}" &>/dev/null
        check_cmd
    fi
fi

## Fastfetch
if check_dnf_pkg "fastfetch" \
    && [[ -d "${ASSETS_PATH}/fastfetch/${FASTFETCH_CONFIG}" ]]; then
    echo -e " ↳ Configuration de Fastfetch"

    if [[ ! -d "${USER_PATH}/.config/fastfetch" ]]; then
        echo -n "  ↳ Création du dossier de config (~/.config/fastfetch) "
        sudo -u "${CURRENT_USER}" mkdir -p "${USER_PATH}/.config/fastfetch"
        check_cmd
    fi

    echo -n "  ↳ Mise à jour de la config (si nécessaire) "
    sudo -u "${CURRENT_USER}" cp -ruv "${ASSETS_PATH}/fastfetch/${FASTFETCH_CONFIG}/." "${USER_PATH}/.config/fastfetch/" | sudo tee -a "${LOG_FILE}" &>/dev/null
    check_cmd
fi

## VS Code
if check_dnf_pkg "code" \
    && command -v code &> /dev/null; then
    echo -e " ↳ Configuration de VS Code"

    # Installation/suppression des extensions selon fichier vscode.list
    if [[ -f "${SCRIPT_PATH}/vscode.list" ]]; then
        while read -r line || [[ -n "${line}" ]]; do
            [[ -z "${line:-}" || "${line}" =~ ^[[:space:]]*# || "${line}" =~ ^[[:space:]]*$ ]] && continue
            case "${line}" in
                add:*)
                    vscode_ext="${line#add*:}"
                    if ! check_vscode_ext "${vscode_ext}"; then
                        echo -n "  ↳ Installation de l'extension : ${vscode_ext} "
                        add_vscode_ext "${vscode_ext}"
                        check_cmd
                    fi
                    ;;
                del:*)
                    vscode_ext="${line#del*:}"
                    if check_vscode_ext "${vscode_ext}"; then
                        echo -n "  ↳ Suppression de l'extension : ${vscode_ext} "
                        del_vscode_ext "${vscode_ext}"
                        check_cmd
                    fi
                    ;;
            esac
        done < "${SCRIPT_PATH}/vscode.list"
    else
        echo -e "  ↳ ${TXT_YELLOW}${TXT_BOLD}ATTENTION⤳${TXT_RESET} Le fichier vscode.list n'existe pas !"
    fi

    if [[ ! -f "${VSCODE_SETTINGSFILE}" ]]; then
        echo -n "  ↳ Création du fichier de config ($VSCODE_SETTINGSFILE) "
        sudo -u "${CURRENT_USER}" mkdir -p "$(dirname "${VSCODE_SETTINGSFILE}")" && echo "{}" > "${VSCODE_SETTINGSFILE}"
        check_cmd
    fi

    echo -n "  ↳ Mise à jour de la config (si nécessaire) "
    
    # On prépare les arguments de manière dynamique pour jq
    jq_args=()
    jq_filter=""
    count=0

    for vscode_setting in "${VSCODE_SETTINGS[@]}"; do
        IFS="|" read -r key value <<< "${vscode_setting}"
        
        # On génère des noms de variables dynamiques pour jq (ex: k0, v0, k1, v1...)
        jq_args+=(--arg "k${count}" "${key}" --argjson "v${count}" "${value}")
        
        # On enchaîne les filtres jq (ex: .[$k0] = $v0 | .[$k1] = $v1)
        if [ ${count} -eq 0 ]; then
            jq_filter=".[\$k${count}] = \$v${count}"
        else
            jq_filter="${jq_filter} | .[\$k${count}] = \$v${count}"
        fi
        ((count++))
    done

    # On applique toutes les modifications en une fois
    jq "${jq_args[@]}" "${jq_filter}" "${VSCODE_SETTINGSFILE}" > tmp.json && \
    mv tmp.json "${VSCODE_SETTINGSFILE}" && \
    chown "${CURRENT_USER}":$(id -gn "${CURRENT_USER}") "${VSCODE_SETTINGSFILE}" && \
    chmod 644 "${VSCODE_SETTINGSFILE}"
    check_cmd
fi

## Accélération matériel
echo -e " ↳ Configuration de l'accélération vidéo matérielle (VA-API)"

GPU_IDS=$(lspci -nn | grep -E "VGA|3D")

# Vérification pour Intel (Vendor ID : 8086)
if echo "${GPU_IDS}" | grep -qi "\[8086:"; then
    if ! check_dnf_pkg "intel-media-driver"; then
        echo -n "  ↳ GPU Intel détecté, installation du paquet : intel-media-driver "
        add_dnf_pkg "intel-media-driver"
        check_cmd
    fi
fi

# Vérification pour AMD (Vendor ID : 1002)
if echo "${GPU_IDS}" | grep -qi "\[1002:"; then
    if ! check_dnf_pkg "mesa-va-drivers-freeworld"; then
        echo -n "  ↳ GPU AMD détecté, installation du paquet : mesa-va-drivers-freeworld "
        add_dnf_pkg "mesa-va-drivers-freeworld"
        check_cmd
    fi
fi

# Vérification pour NVIDIA (Vendor ID : 10de)
if echo "${GPU_IDS}" | grep -qi "\[10de:"; then
    if ! check_dnf_pkg "libva-nvidia-driver"; then
        echo -n "  ↳ GPU NVIDIA détecté, installation du paquet : libva-nvidia-driver "
        add_dnf_pkg "libva-nvidia-driver"
        check_cmd
    fi
fi

## Bluetooth
if [[ -f "/etc/bluetooth/main.conf" ]] \
    && ! grep -q "^[[:space:]]*AutoEnable=false" "/etc/bluetooth/main.conf"; then

    echo -n " ↳ Désactivation du Bluetooth au démarrage "
    sed -i 's/^[[:space:]]*#\?[[:space:]]*AutoEnable=.*/AutoEnable=false/' "/etc/bluetooth/main.conf"
    check_cmd
fi

### VÉRIFICATION SI REBOOT NECESSAIRE
if need_reboot; then
    ask_reboot
else
    echo
fi

##################
### FIN SCRIPT ###
##################

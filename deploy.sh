#!/bin/bash

__os_type_dir__="${__dotfiles_dir__}/os_type"
__macos_setup_dir__="${__os_type_dir__}/macos"
__linux_setup_dir__="${__os_type_dir__}/linux"
__windows_setup_dir__="${__os_type_dir__}/windows"
__wsl_dir__="${__windows_setup_dir__}/wsl"


# Initialize tool-specific directory variables (used by setup.sh)
__aws_functions_dir__="${__sre_tools_dir__}/aws/defaults"
__azure_functions_dir__="${__sre_tools_dir__}/azure/defaults"
__docker_functions_dir__="${__sre_tools_dir__}/docker"
__kubernetes_functions_dir__="${__sre_tools_dir__}/kubernetes"
__python_functions_dir__="${__sre_tools_dir__}/python"
__ai_cursor_dir__="${__dotfiles_dir__}/ai/cursor"

# Initialize base directory variables
# Cache OS detection (computed once, used multiple times)
function __detect_os_type__() {
    # Use OSTYPE first (fastest, bash builtin variable)
    if [[ "$OSTYPE" == "darwin"* ]]; then
        echo "macos"
        return
    elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
        # Check for WSL - use /proc/version check first (faster than wsl.exe)
        if [[ -f /proc/version ]] && grep -qi "microsoft" /proc/version 2>/dev/null; then
            echo "wsl"
        else
            echo "linux"
        fi
        return
    fi
    
    # Windows detection fallback (slower checks)
    local uname_o
    uname_o=$(uname -o 2>/dev/null)
    if [[ "$uname_o" == "Msys" ]] || [[ "$uname_o" == "Cygwin" ]]; then
        echo "windows"
        return
    fi
    
    # Final WSL check (slowest - external command)
    if command -v wsl.exe &>/dev/null && wsl.exe --status &>/dev/null 2>&1; then
        echo "wsl"
        return
    fi
    
    echo "unknown"
}

# Cache OS type detection
__OS_TYPE=$(__detect_os_type__)
unset -f __detect_os_type__  # Clean up function after use

function __source_env_functions__() {
    # This is to source key values for the SRE tools and hidden dotfiles and users
    [[ -f "$__bash_config_dir__/env.sh" ]] && source "$__bash_config_dir__/env.sh"
    [[ -f "$__bash_config_dir__/public_env.sh" ]] && source "$__bash_config_dir__/public_env.sh"
    [[ -f "$__bash_config_dir__/tmp/env.sh" ]] && source "$__bash_config_dir__/tmp/env.sh"

    unset -f __source_env_functions__  # Clean up function after use
}

function __source_bashrc_functions__() {
    [[ -f /etc/bashrc ]] && source /etc/bashrc
    [[ -f "$__bash_config_dir__/.bash_aliases" ]] && source "$__bash_config_dir__/.bash_aliases"
    [[ -f "$__bash_config_dir__/.bash_functions" ]] && source "$__bash_config_dir__/.bash_functions"
    [[ -f "$__bash_config_dir__/namespace-stuck.sh" ]] && source "$__bash_config_dir__/namespace-stuck.sh"

    unset -f __source_bashrc_functions__  # Clean up function after use
}


function __source_os_type_functions__() {
    # This is the main .bashrc file for Windows WSL setup
    # It includes functions and configurations for WSL environment setup

    case "$__OS_TYPE" in
        windows|wsl)
            ISWINDOWS="TRUE"
            
            [[ -f "$__wsl_dir__/help.sh" ]] && source "$__wsl_dir__/help.sh"
            [[ -f "$__windows_setup_dir__/setup.sh" ]] && source "$__windows_setup_dir__/setup.sh"
            ;;
        macos)
            ISMACOS="TRUE"
            # Source MacOS specific bashrc and setup scripts
            echo -e "   ${MAGENTA}MacOS OS.${NC}"
            [[ -f "$__macos_setup_dir__/macos_setup.sh" ]] && source "$__macos_setup_dir__/macos_setup.sh"
            ;;
        linux)
            ISLINUX="TRUE"
            # Source Linux specific bashrc and setup scripts
            echo -e "   ${MAGENTA}Linux OS.${NC}"
            [[ -f "$__linux_setup_dir__/linux_setup.sh" ]] && source "$__linux_setup_dir__/linux_setup.sh"
            ;;
        *)
            echo "This OS is not specifically supported by this .bashrc setup."
            ;;
    esac

    unset -f __source_os_type_functions__  # Clean up function after use
    unset __os_type_dir__
    unset __macos_setup_dir__
    unset __linux_setup_dir__
    unset __windows_setup_dir__
    unset __wsl_dir__
}

function __source_cloud_setup__() {
    # Use command -v (bash builtin) instead of --version (external command) - much faster
    if command -v aws &>/dev/null; then
        [[ -f "$__aws_functions_dir__/setup.sh" ]] && source "$__aws_functions_dir__/setup.sh"
    fi

    if command -v az &>/dev/null; then
        [[ -f "$__azure_functions_dir__/setup.sh" ]] && source "$__azure_functions_dir__/setup.sh"
    fi

    unset -f __source_cloud_setup__  # Clean up function after use
    unset __aws_functions_dir__
    unset __azure_functions_dir__
}

function __source_docker_functions__() {
    # Use command -v (bash builtin) instead of --version (external command) - much faster
    if command -v docker &>/dev/null; then
        [[ -f "$__docker_functions_dir__/defaults/docker_functions.sh" ]] && source "$__docker_functions_dir__/defaults/docker_functions.sh"
        [[ -f "$__docker_functions_dir__/help.sh" ]] && source "$__docker_functions_dir__/help.sh"
    fi

    unset -f __source_docker_functions__  # Clean up function after use
    unset __docker_functions_dir__
}

function __source_kubernetes_functions__() {
    # Use command -v (bash builtin) instead of version --client (external command) - much faster
    if command -v kubectl &>/dev/null; then
        [[ -f "$__kubernetes_functions_dir__/defaults/kubernetes_functions.sh" ]] && source "$__kubernetes_functions_dir__/defaults/kubernetes_functions.sh"
        [[ -f "$__kubernetes_functions_dir__/help.sh" ]] && source "$__kubernetes_functions_dir__/help.sh"
    fi
    unset -f __source_kubernetes_functions__  # Clean up function after use
    unset __kubernetes_functions_dir__
}

function __source_git_functions() {
    # Use command -v (bash builtin) instead of --version (external command) - much faster
    if command -v git &>/dev/null; then
        [[ -f "$__bash_config_dir__/git_files/gitconfig.sh" ]] && source "$__bash_config_dir__/git_files/gitconfig.sh"
        [[ -f "$__bash_config_dir__/git_files/git_functions.sh" ]] && source "$__bash_config_dir__/git_files/git_functions.sh"
        [[ -f "$__bash_config_dir__/git_files/help.sh" ]] && source "$__bash_config_dir__/git_files/help.sh"
        [[ -f "$__bash_config_dir__/git_files/git_creds_broken.sh" ]] && source "$__bash_config_dir__/git_files/git_creds_broken.sh"
    fi
    unset -f __source_git_functions  # Clean up function after use
}

function __source_ai__() {
    # Function definitions only (ai_sync, setup_ai_tools); linking runs on demand
    [[ -f "${__dotfiles_dir__}/ai/setup.sh" ]] && source "${__dotfiles_dir__}/ai/setup.sh"

    unset -f __source_ai__  # Clean up function after use
}

function __source_ai_cursor__() {
    # Function definitions only (cursor_clone, cursor_update); no work happens at source time
    [[ -f "${__ai_cursor_dir__}/setup.sh" ]] && source "${__ai_cursor_dir__}/setup.sh"

    unset -f __source_ai_cursor__  # Clean up function after use
    unset __ai_cursor_dir__
}

function __source_default_python__() {
    if command -v python &>/dev/null; then 
        [[ -f "${__python_functions_dir__}/help.sh" ]] && source "${__python_functions_dir__}/help.sh";
        [[ -f "${__python_functions_dir__}/defaults/python-functions.sh" ]] && source "${__python_functions_dir__}/defaults/python-functions.sh";
    fi
    
    unset -f __source_default_python__  # Clean up function after use
    unset __python_functions_dir__
}


function __source_default_tshl__() {
    export __tshl_functions_dir__="${__sre_tools_dir__}/tsh"
    if command -v tsh &>/dev/null; then
        [[ -f "${__tshl_functions_dir__}/setup.sh" ]] && source "${__tshl_functions_dir__}/setup.sh"
        # Source user-specific connection scripts
        for file in "${SRE_TOOLS_DIR}/tsh/defaults/users/"*.sh; do
            [ -e "$file" ] && source "$file"
        done
    fi

    unset -f __source_default_tshl__  # Clean up function after use
}


function reload_sre_tools() {
    [[ -f "${__sre_tools_dir__}/setup.sh" ]] && source "${__sre_tools_dir__}/setup.sh"
    [[ -f "${__sre_tools_dir__}/help.sh" ]] && source "${__sre_tools_dir__}/help.sh"
}

# Source functions in order
__source_bashrc_functions__
__source_env_functions__
__source_os_type_functions__
__source_git_functions
__source_ai__
__source_ai_cursor__
__source_cloud_setup__
__source_docker_functions__
__source_kubernetes_functions__
__source_default_python__
__source_default_tshl__
reload_sre_tools

unset -f __source_bashrc_functions__
unset -f __source_env_functions__
unset -f __source_os_type_functions__
unset -f __source_git_functions
unset -f __source_ai__
unset -f __source_ai_cursor__
unset -f __source_cloud_setup__
unset -f __source_docker_functions__
unset -f __source_kubernetes_functions__
unset -f __source_default_python__
unset -f __source_default_tshl__
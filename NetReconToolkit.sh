#! /bin/bash

# ===========================
#    Defining Colors
# ===========================

red="\e[1;31m"
blue="\e[1;34m"
green="\e[1;32m"
yellow="\e[1;33m"
bold="\e[1m"
reset="\e[0m"

# ===========================
#    Function Bodies
# ===========================

banner() {
    netrecon=$(figlet -f standard "NetRecon Toolkit")
    echo

    i=0
    while IFS= read -r line; do
        i=$((i+1))
        if (( i % 2 == 0 )); then
            echo -e "${blue}${line}${reset}"
        else
            echo -e "${red}${line}${reset}"
        fi
    done <<< "$netrecon"
    echo
}

check_deps() {
    echo -e "${blue}======================"
    echo "|  Dependency Check  |" 
    echo "======================"
    echo

    echo -e "${red}[*] Cecking system dependencies.....${reset}"
    sleep 2

    dependencies=("figlet" "nmap" "curl" "gobuster")

    for tool in "${dependencies[@]}"; do
        if ! command -v $tool >/dev/null 2>&1; then
            echo "[-] Missing dependency: $tool"
            exit 1
        fi
    done
    echo "No missing dependecy found starting NetRecon tool....."
    sleep 3
}

input_validation() {
    my_ip=$(ip -4 addr show | grep /24 | awk '{print $2}')

    echo -e "${yellow}[*] USERNAME = $(whoami) ${reset}"
    echo -e "${yellow}[*] IP_ADDRESS = $my_ip ${reset}"

    echo
    echo -e "${blue}======================"
    echo "|     Ping Check     |" 
    echo "======================"
    echo

    echo -e "${yellow}[+] Enter the IP of the target machine: ${reset}"
    read target_ip

    scan_output=$(nmap -sn $target_ip) 

    if [[ -z "$target_ip" ]]; then
        echo "No IP was entered, exiting....."
        exit 1
    fi

    if ! echo "$scan_output" | grep -q "Host is up"; then
        echo "No hosts are up, exiting....."            
        exit 1
    fi 
}

directory_enum() {
    target_site=$1
    
    echo -e "${blue}[*] Starting Web Enumeration on target ip: $target_site ${reset}"
    echo "---------------------------------------------------"

    echo -e "${yellow}[*] Fetching HTTP Headers...${reset}"
    curl -s -L -I "http://$target_site:8080" | grep -E "Server|X-Powered-By|Location" | sed 's/^/    /'

    page_title=$(curl -s -L "$target_site" | grep -oP '(?<=<title>)(.*)(?=</title>)' | head -n 1)
    if [[ -n "$page_title" ]]; then
        echo -e "${green}[+] Page Title: ${bold}\"$page_title\"${reset}"
    else
        echo -e "${red}[!] No Page Title found.${reset}"
    fi

    echo -e "${yellow}[*] Checking robots.txt...${reset}"
    if curl -s -o /dev/null -w "%{http_code}" "http://$target_site/robots.txt" | grep -q "200"; then
        echo -e "${green}[+] robots.txt found! Head contents:${reset}"
        curl -s "http://$target_site/robots.txt" | head -n 5 | sed 's/^/    /'
    else
        echo -e "${red}[-] No robots.txt found.${reset}"
    fi

    echo -e "\n${yellow}[?] Do you want to launch Gobuster on $target_site? (y/n)${reset}"
    read choice

    if [[ "$choice" == "y" ]]; then
        echo -e "\n${yellow}[?] Do you want to use default worldlist or specify one yourself (default/specify)${reset}"
        read choice2

        if [[ "$choice2" == "default" ]]; then
            wordlist="/usr/share/wordlists/dirb/common.txt"
        
            if [[ ! -f "$wordlist" ]]; then
                echo -e "${red}[!] Wordlist not found at $wordlist.${reset}"
                echo "Please install wordlists (sudo apt install wordlists) or edit the script."
                return
            fi

            echo -e "${blue}[*] Running Gobuster (This may take time)...${reset}"
            gobuster dir -u "http://$target_site:8080" -w "$wordlist" -q -n > gobuster_out.txt
            echo -e "${green}[+] Gobuster Scan Complete. analyzing results...${reset}"

            count=$(wc -l < gobuster_out.txt)
            echo -e "Found $count directories/files."

            echo -e "${yellow}[*] Interesting Findings:${reset}"
            grep -E "admin|login|conf|backup|\.sql|\.db|dashboard" gobuster_out.txt --color=always
        
            echo -e "${blue}[*] Full list saved to 'gobuster_out.txt'${reset}"
        else
            echo -e "\n${yellow}[*] Enter worldlist path${reset}"
            read path

            if [[ ! -f "$path" ]]; then
                echo -e "${red}[!] Wordlist not found at $path.${reset}"
                echo "Please enter correct path for the wordlist"
                return
            fi

            echo -e "${blue}[*] Running Gobuster (This may take time)...${reset}"
            gobuster dir -u "$target_site" -w "$path" -q -n > gobuster_out.txt
            echo -e "${green}[+] Gobuster Scan Complete. analyzing results...${reset}"

            count=$(wc -l < gobuster_out.txt)
            echo -e "Found $count directories/files."

            echo -e "${yellow}[*] Interesting Findings:${reset}"
            grep -E "admin|login|conf|backup|\.sql|\.db|dashboard" gobuster_out.txt --color=always
        fi
    else
        echo "[-] Skipping Gobuster."
    fi
}

red_team_recon() {
    echo -e "${yellow}[+] Hosts found: ${reset}"
    echo "$scan_output"

    found_ips=$(echo "$scan_output" | grep "Nmap scan report for" | awk '{print $NF}' | tr -d '()')
    echo

    echo -e "${yellow}[*] Available live hosts:${reset}"
    i=1
    declare -A indexed_ips
    for ip in $found_ips; do
        echo "  [$i] $ip"
        indexed_ips[$i]=$ip
        ((i++))
    done
    echo

    echo -e "${yellow}[?] Enter the number of the IP you want to scan (example: 1 or 2 or 3):${reset}"
    read -a selected_indices

    selected_ips=()
    for idx in "${selected_indices[@]}"; do
        if [[ -n "${indexed_ips[$idx]}" ]]; then
            selected_ips+=("${indexed_ips[$idx]}")
        else
            echo -e "${red}[!] Invalid selection: $idx${reset}"
        fi
    done

    >tempdata.txt
    for ip in ${selected_ips[@]}; do
        echo -e "${blue}[*] Starting Service & Script scan on: ${bold}$ip${reset}"
        echo "---------------------------------------------------"

        nmap -sV -sC $ip > current_scan.txt
        cat current_scan.txt >> tempdata.txt
        cat current_scan.txt

        echo -e "${green}[+] Scan complete for $ip${reset}"

        if grep -q "80/tcp.*open" current_scan.txt; then
            directory_enum $ip
        fi

        rm current_scan.txt

    done
}

# ===========================
#    Main Execution FLow
# ===========================

check_deps

echo $(clear)

banner

input_validation

red_team_recon
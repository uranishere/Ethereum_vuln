#!/usr/bin/env bash

set -Eeuo pipefail

if (( EUID != 0 )); then
    printf 'Run this script with sudo: sudo ./deploy.sh\n' >&2
    exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
CONTRACTS_DIR="$PROJECT_DIR/smart_contracts"
COMPOSE_FILE="$SCRIPT_DIR/compose.yaml"
RPC_URL='http://127.0.0.1:8545'
STARTED=false
DEPLOYMENT_FILE=''
STAGE='initialization'

fail() {
    printf '%s\n' "$*" >&2
    exit 1
}

install_hint() {
    local package="$1"
    if command -v apt-get >/dev/null 2>&1; then
        if [[ "$package" == docker ]]; then
            printf 'Install it with: sudo apt update && sudo apt install docker.io\n'
        elif [[ "$package" == compose ]]; then
            printf 'Install it with: sudo apt update && sudo apt install docker-compose\n'
            printf 'With Docker official repositories: sudo apt install docker-compose-plugin\n'
        else
            printf 'Install it with: sudo apt update && sudo apt install %s\n' "$package"
        fi
    else
        case "$package" in
            docker|compose)
                printf 'Install Docker Engine and the Compose plugin: https://docs.docker.com/get-started/get-docker/\n'
                ;;
            *) printf 'Install %s using your system package manager.\n' "$package" ;;
        esac
    fi
}

compose() {
    docker compose --ansi never --progress plain --project-directory "$SCRIPT_DIR" -f "$COMPOSE_FILE" "$@"
}

container() {
    compose exec -T --interactive=false --user 0:0 -e HOME=/root anvil \
        timeout --signal=TERM --kill-after=5s 300s "$@" </dev/null
}

cleanup() {
    local status=$?
    trap - EXIT INT TERM ERR
    if [[ "$STARTED" == true ]]; then
        printf '\nStopping and removing the Docker instance.\n'
        if ! compose down --timeout 10; then
            printf 'Cleanup failed. Run: ' >&2
            printf 'sudo docker compose -f %q down\n' "$COMPOSE_FILE" >&2
            status=1
        fi
    fi
    if [[ -n "$DEPLOYMENT_FILE" ]]; then
        rm -f -- "$DEPLOYMENT_FILE"
    fi
    exit "$status"
}

handle_error() {
    local status="$1"
    trap - ERR
    printf '\nFailed during %s (exit code %s).\n' "$STAGE" "$status" >&2
    if [[ "$status" == 124 || "$status" == 137 ]]; then
        printf 'The container command exceeded its time limit or was killed.\n' >&2
    fi
    printf 'The command output above contains the error.\n' >&2
    if [[ "$STARTED" == true ]]; then
        compose ps --all >&2 || true
        compose logs --no-color --tail 60 anvil >&2 || true
    fi
    exit "$status"
}

check_dependencies() {
    local missing=false tool
    for tool in docker jq; do
        if ! command -v "$tool" >/dev/null 2>&1; then
            printf 'Missing dependency: %s\n' "$tool" >&2
            install_hint "$tool" >&2
            missing=true
        fi
    done
    [[ "$missing" == false ]] || exit 1
    if ! docker compose version; then
        printf 'Docker Compose is unavailable.\n' >&2
        install_hint compose >&2
        exit 1
    fi
    if ! docker info >/dev/null; then
        printf 'Docker is not accessible. Start Docker and try again.\n' >&2
        if command -v systemctl >/dev/null 2>&1; then
            printf 'Start it with: sudo systemctl start docker\n' >&2
        fi
        exit 1
    fi
    if ! docker buildx version >/dev/null 2>&1; then
        printf 'Docker Buildx is unavailable.\n' >&2
        install_hint docker-buildx >&2
        if command -v apt-get >/dev/null 2>&1; then
            printf 'With Docker official repositories: sudo apt install docker-buildx-plugin\n' >&2
        fi
        exit 1
    fi
    [[ -f "$COMPOSE_FILE" ]] || fail "Compose file not found: $COMPOSE_FILE"
    [[ -d "$CONTRACTS_DIR" ]] || fail "Contract directory not found: $CONTRACTS_DIR"
    compose config --quiet
}

select_contract() {
    local directory selection target_file
    local -a scenarios=()
    shopt -s nullglob
    for directory in "$CONTRACTS_DIR"/*/; do
        scenarios+=("$(basename -- "$directory")")
    done
    (( ${#scenarios[@]} > 0 )) || fail 'No smart contract projects were found.'
    printf '\nAvailable smart contract projects:\n'
    printf '  %s\n' "${scenarios[@]}"
    while true; do
        read -r -p 'Project to deploy [default]: ' selection || fail 'No project selected.'
        selection="${selection:-default}"
        for directory in "${scenarios[@]}"; do
            if [[ "$selection" == "$directory" ]]; then
                SCENARIO="$selection"
                SCENARIO_DIR="$CONTRACTS_DIR/$SCENARIO"
                [[ -f "$SCENARIO_DIR/foundry.toml" ]] || fail 'The selected project has no foundry.toml.'
                target_file="$SCENARIO_DIR/deploy.target"
                [[ -f "$target_file" ]] || fail 'The selected project needs a deploy.target file containing source.sol:ContractName.'
                TARGET="$(tr -d '\r\n' < "$target_file")"
                [[ "$TARGET" =~ ^[a-zA-Z0-9_./-]+:[a-zA-Z_][a-zA-Z0-9_]*$ ]] || fail 'Invalid deployment target.'
                [[ "$TARGET" != /* && "$TARGET" != *../* ]] || fail 'The deployment target must stay inside the selected project.'
                [[ -f "$SCENARIO_DIR/${TARGET%:*}" ]] || fail 'The deployment source file does not exist.'
                return
            fi
        done
        printf 'Unknown project. Select one of the listed names.\n'
    done
}

deploy_contract() {
    local accounts chain_id bytecode
    local -a arguments=()
    local -a project_options=(
        --root "/workspace/smart_contracts/$SCENARIO"
        --out "/tmp/ethereum-vuln/$SCENARIO/out"
        --cache-path "/tmp/ethereum-vuln/$SCENARIO/cache"
    )
    STAGE='Docker startup'
    STARTED=true
    printf '\nBuilding the environment and starting Anvil.\n'
    compose up --build --force-recreate -d --wait --wait-timeout 120 anvil
    STAGE='Anvil readiness check'
    chain_id="$(container cast chain-id --rpc-url "$RPC_URL")"
    [[ "$chain_id" == 31337 ]] || fail "Unexpected chain ID: $chain_id"
    accounts="$(container cast rpc eth_accounts --rpc-url "$RPC_URL")"
    SENDER="$(printf '%s' "$accounts" | jq -er '.[0] | select(test("^0x[0-9a-fA-F]{40}$"))')"
    STAGE='contract compilation'
    printf '\nCompiling %s inside Docker.\n' "$SCENARIO"
    container forge build "${project_options[@]}" --force
    printf 'Compilation completed inside Docker.\n'
    if [[ -f "$SCENARIO_DIR/constructor.args" ]]; then
        mapfile -t arguments < "$SCENARIO_DIR/constructor.args"
        arguments=("${arguments[@]%$'\r'}")
    fi
    STAGE='contract deployment'
    printf '\nDeploying %s.\n' "$TARGET"
    DEPLOYMENT_FILE="$(mktemp)"
    local -a command=(forge create "$TARGET" "${project_options[@]}" --rpc-url "$RPC_URL" --from "$SENDER" --unlocked --broadcast --json)
    if (( ${#arguments[@]} > 0 )); then
        command+=(--constructor-args "${arguments[@]}")
    fi
    container "${command[@]}" | tee "$DEPLOYMENT_FILE"
    ADDRESS="$(jq -er '.deployedTo | select(test("^0x[0-9a-fA-F]{40}$"))' "$DEPLOYMENT_FILE")"
    TRANSACTION="$(jq -er '.transactionHash | select(test("^0x[0-9a-fA-F]{64}$"))' "$DEPLOYMENT_FILE")"
    STAGE='deployment verification'
    bytecode="$(container cast code "$ADDRESS" --rpc-url "$RPC_URL")"
    [[ "$bytecode" =~ ^0x[0-9a-fA-F]+$ && "$bytecode" != 0x ]] || fail 'No contract bytecode was found at the deployed address.'
}

show_results() {
    local -a prefix=(sudo docker compose -f "$COMPOSE_FILE" exec -T --interactive=false anvil)
    printf '\nDeployment completed.\n'
    printf 'RPC: %s\nChain ID: 31337\nProject: %s\n' "$RPC_URL" "$SCENARIO"
    printf 'Deployer: %s\nContract: %s\nTransaction: %s\n' "$SENDER" "$ADDRESS" "$TRANSACTION"
    printf 'Test accounts:\n'
    container cast rpc eth_accounts --rpc-url "$RPC_URL" | jq -r '.[]'
    if [[ "$SCENARIO" == default && "$TARGET" == src/Echo.sol:Echo ]]; then
        printf '\nPrint the text:\n'
        printf '%q ' "${prefix[@]}" cast call "$ADDRESS" 'echo()(string)' --rpc-url "$RPC_URL"
        printf '\n\nChange the text:\n'
        printf '%q ' "${prefix[@]}" cast send "$ADDRESS" 'setText(string)' 'Hello ENSIAS!' --rpc-url "$RPC_URL" --from "$SENDER" --unlocked
        printf '\n'
    fi
    if [[ "$SCENARIO" == undergassing && "$TARGET" == src/UndergassingClaims.sol:UndergassingClaims ]]; then
        local claim_id='0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
        local recipient_address
        recipient_address="$(container cast call "$ADDRESS" 'testRecipient()(address)' --rpc-url "$RPC_URL")"
        printf '\nUndergassing scenario. Save this shell function in the terminal used for testing:\n'
        printf 'claim_id=%s\n' "$claim_id"
        printf 'gateway=%s\n' "$ADDRESS"
        printf 'recipient=%s\n' "$recipient_address"
        printf 'sender=%s\n' "$SENDER"
        printf 'rpc=%s\n' "$RPC_URL"
        printf 'create_claim() { sudo docker compose -f %q exec -T --interactive=false anvil cast send "$gateway" '\''createClaim(bytes32,address)'\'' "$claim_id" "$recipient" --value 1ether --rpc-url "$rpc" --from "$sender" --unlocked; }\n' "$COMPOSE_FILE"
        printf 'process_claim() { sudo docker compose -f %q exec -T --interactive=false anvil cast send "$gateway" '\''processClaim(bytes32,uint256)'\'' "$claim_id" "$1" --rpc-url "$rpc" --from "$2" --unlocked; }\n' "$COMPOSE_FILE"
        printf '\nCreate a funded claim for the test recipient:\ncreate_claim\n'
        printf '\nReproduce the low-gas attempt from the first relay account:\nprocess_claim 2300 0x70997970C51812dc3A010C7d01b50e0d17dc79C8\n'
        printf '\nInspect the claim. The processed field is true and paid is false after the failed payment:\n'
        printf '%q ' "${prefix[@]}" cast call "$ADDRESS" 'claims(bytes32)((address,uint256,bool,bool))' "$claim_id" --rpc-url "$RPC_URL"
        printf '\n\nAttempt the same claim from a second relay account. The contract reverts with Claim already processed:\nprocess_claim 100000 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC\n'
        printf '\nThe recipient balance remains unchanged because the first payment failed.\n'
    fi
}

wait_for_exit() {
    local input
    printf '\nUse another terminal to test the contract.\n'
    printf 'Type exit, quit, q, or press Ctrl+C to stop and remove the Docker instance.\n'
    while read -r -p '> ' input; do
        case "$input" in
            exit|quit|q) return ;;
            '') ;;
            *) printf 'Type exit, quit, q, or press Ctrl+C to stop.\n' ;;
        esac
    done
}

main() {
    check_dependencies
    select_contract
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'handle_error "$?"' ERR
    deploy_contract
    STAGE='deployment summary'
    show_results
    wait_for_exit
}

main "$@"

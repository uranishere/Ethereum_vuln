# Ethereum Vulnerability Lab

Ethereum Vulnerability Lab is an ENSIAS academic mini-project focused on the analysis of gas-related vulnerabilities in Ethereum smart contracts. The project aims to study three representative scenarios, reproduce their effects in a local environment, and evaluate mitigations through automated tests and gas measurements.

The planned environment combines Docker, Foundry, and Anvil with a web dashboard for deploying contracts, interacting with them, and observing transaction results and gas consumption. The project will include vulnerable and corrected contract versions, security tests, static analysis, and documentation in accordance with the course requirements. All experiments will use a local blockchain and test funds.

The project currently provides a Docker-based local EVM environment and an interactive deployment script.

## Local Environment

Manual deployment is handled by `evm/deploy.sh`. Run the script with sudo from a Bash environment. It checks Docker, Compose, Buildx, and jq, and provides installation instructions for missing dependencies. The environment uses the official Foundry image, which includes Anvil, Forge, and Cast.

The script lists the projects in `smart_contracts/` and asks which one to deploy, selecting `default` when no name is entered. It builds the Docker image, starts a fresh Anvil instance, checks readiness, recompiles the selected project inside Docker, and deploys its contract using an unlocked test account. Build and deployment output remain visible, and failures include diagnostic information. Container commands run without interactive input and have a five-minute time limit.

The RPC endpoint is `http://127.0.0.1:8545`, with chain ID `31337` and a block gas limit of `30000000`. Chain state is temporary and is reset when Anvil restarts.

After deployment, the script displays the RPC endpoint, chain ID, deployer and contract addresses, transaction hash, and test accounts. Keep it open and use another terminal to interact with the contract. Typing `exit`, `quit`, or `q`, or pressing Ctrl+C, stops and removes the Docker instance. The same cleanup runs if deployment fails.

Each scenario is a Foundry project under `smart_contracts/`, with a `foundry.toml` file and a `deploy.target` file containing its source path and contract name in the form `src/Contract.sol:Contract`. An optional `constructor.args` file supplies one constructor argument per line. Sources are mounted read-only. The compiler, build artifacts, and compilation cache stay inside the container and are removed with the instance. Foundry is not required on the host.

The `default` project contains an `Echo` contract initialized with `Hello World!`. Anyone can update its text with `setText(string)` and read it with `echo()`. Updates emit a `TextUpdated` event. When this project is deployed, the script prints ready-to-use commands for reading and changing the text.

## License

This project is licensed under the [MIT License](LICENSE).

## Authors

- Rania Hennouche
- Adam Mrani
- Ayman Benayad

Supervised by Prof. Abdellatif Kobbane at ENSIAS.

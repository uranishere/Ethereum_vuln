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

The `undergassing` project models relayed refunds. A claimant funds a request to a recipient contract, then a relayer processes it with a caller-selected gas allowance. The vulnerable implementation marks the request processed before attempting the payout and keeps that state when the recipient runs out of gas. A second relayer therefore cannot retry the unpaid request. The deployment script prints the scenario-specific commands and uses local test accounts only.

## Theoretical Study of Vulnerabilities

### Insufficient Gas / Undergassing

Undergassing occurs when an actor supplies insufficient gas to an operation and the application handles its failure incorrectly. The security impact depends on whether the failed operation leaves a lasting effect, such as consuming a request that was never fulfilled.

A transaction can contain several calls between contracts. An external call can run out of gas while its caller still has enough gas to continue. Low-level calls report failure through a boolean result, which the caller must handle. EIP-150 limits the gas forwarded to a call and can leave gas available in the caller after the callee fails. See the [Solidity error-handling documentation](https://docs.soliditylang.org/en/latest/control-structures.html#error-handling-assert-require-revert-and-exceptions) and [EIP-150](https://eips.ethereum.org/EIPS/eip-150).

#### Conditions and Root Cause

The vulnerable design combines control over the gas supplied to an external call with incorrect handling of a failed call. In this project, a relayer chooses the forwarded gas allowance, and the gateway keeps the request marked as processed even when the payment fails. The defect is the persistence of that processed state without a successful payment. A transaction that simply runs out of gas and rolls back the application's changes does not by itself demonstrate this vulnerability.

#### Refund Scenario

A claimant funds a refund request addressed to a recipient contract. Relayers can submit the request on the claimant's behalf. The recipient records received funds in storage, which requires gas.

The vulnerable gateway marks the request as processed and then attempts the payment. If the recipient receives insufficient gas, its execution fails and the payment is rolled back. The gateway records the failed result but still completes its own execution. The resulting state is `processed = true` and `paid = false`.

A second relayer subsequently encounters an already processed request and cannot retry the payment. The unpaid funds remain in the gateway, and the example provides no recovery function. This produces a denial of service for that refund and an inconsistency between the request's completion status and the actual payment. Other requests can remain usable.

#### Remediation

The reference file [SAFE_UndergassingClaims.sol](smart_contracts/undergassing/src/SAFE_UndergassingClaims.sol) checks the payment result and reverts when it fails. The unsuccessful attempt leaves the request available for another relayer. A successful payment marks the request as processed. The deployment target continues to select the vulnerable contract.

The intended properties are that a failed payment preserves the ability to retry, a successful request cannot be paid twice, and the recorded state agrees with the payment outcome. These properties require automated tests before the remediation is considered validated. The reference addresses undergassing only. Its external-call ordering also requires reentrancy protection before use with arbitrary recipient contracts.

## License

This project is licensed under the [MIT License](LICENSE).

## Authors

- Rania Hennouche
- Adam Mrani
- Ayman Benayad

Supervised by Prof. Abdellatif Kobbane at ENSIAS.

FROM ghcr.io/foundry-rs/foundry:latest

WORKDIR /workspace

EXPOSE 8545

ENTRYPOINT ["anvil"]
CMD ["--host", "0.0.0.0", "--port", "8545", "--chain-id", "31337", "--gas-limit", "30000000"]

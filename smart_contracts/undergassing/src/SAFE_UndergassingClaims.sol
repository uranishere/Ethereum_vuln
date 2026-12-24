pragma solidity >=0.8.0;

contract SafeUndergassingRecipient {
    uint256 public received;

    receive() external payable {
        received += msg.value;
    }
}

contract SAFE_UndergassingClaims {
    struct Claim {
        address payable recipient;
        uint256 amount;
        bool processed;
    }

    mapping(bytes32 => Claim) public claims;
    SafeUndergassingRecipient public immutable testRecipient;

    event ClaimCreated(bytes32 indexed claimId, address indexed claimant, address recipient, uint256 amount);
    event ClaimProcessed(bytes32 indexed claimId, address indexed relayer, uint256 forwardedGas);

    constructor() {
        testRecipient = new SafeUndergassingRecipient();
    }

    function createClaim(bytes32 claimId, address payable recipient) external payable {
        require(claimId != bytes32(0), "Invalid claim id");
        require(recipient != address(0), "Invalid recipient");
        require(msg.value > 0, "Claim must be funded");
        require(claims[claimId].recipient == address(0), "Claim already exists");

        claims[claimId] = Claim({recipient: recipient, amount: msg.value, processed: false});
        emit ClaimCreated(claimId, msg.sender, recipient, msg.value);
    }

    function processClaim(bytes32 claimId, uint256 forwardedGas) external {
        Claim storage claim = claims[claimId];
        require(claim.recipient != address(0), "Unknown claim");
        require(!claim.processed, "Claim already processed");

        (bool success,) = claim.recipient.call{value: claim.amount, gas: forwardedGas}("");
        require(success, "Claim payment failed");

        // A failed payment reverts the transaction, including all state changes, so another relay can retry the claim.
        claim.processed = true;

        emit ClaimProcessed(claimId, msg.sender, forwardedGas);
    }
}

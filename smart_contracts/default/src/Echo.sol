pragma solidity >=0.8.0;

contract Echo {
    string private text = "Hello World!";

    event TextUpdated(address indexed sender, string text);

    function setText(string calldata newText) external {
        text = newText;
        emit TextUpdated(msg.sender, newText);
    }

    function echo() external view returns (string memory) {
        return text;
    }
}

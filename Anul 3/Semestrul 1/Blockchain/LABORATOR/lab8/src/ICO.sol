// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

contract ICOToken {
    string public constant name = "ICO Token";
    string public constant symbol = "ICOT";
    uint8 public constant decimals = 18;

    address public immutable issuer;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor() {
        issuer = msg.sender;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 permitted = allowance[from][msg.sender];
        require(permitted >= amount, "ERC20: insufficient allowance");
        if (permitted != type(uint256).max) {
            allowance[from][msg.sender] = permitted - amount;
        }

        _transfer(from, to, amount);
        return true;
    }

    function mint(address to, uint256 amount) external {
        require(msg.sender == issuer, "ERC20: caller is not issuer");
        require(to != address(0), "ERC20: mint to zero address");

        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(to != address(0), "ERC20: transfer to zero address");
        require(balanceOf[from] >= amount, "ERC20: insufficient balance");

        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
    }
}

contract ICO {
    address public owner;
    uint256 public startDate;
    uint256 public endDate;
    uint256 public unitPrice;
    uint256 public minTokens;

    uint256 public totalRaised;

    bool public initialized;
    bool public finalized;
    bool public successful;

    mapping(address => uint256) public investments;

    ICOToken public token;
    address[] private investors;

    event InvestmentReceived(
        address indexed investor,
        uint256 amount,
        uint256 tokens
    );

    event ICOFinalized(
        bool successful,
        uint256 totalRaised
    );

    event TokensDistributed(
        address indexed investor,
        uint256 amount
    );

    event RefundClaimed(
        address indexed investor,
        uint256 amount
    );

    function initialize(
        uint256 _startDate,
        uint256 _endDate,
        uint256 _unitPrice,
        uint256 _minTokens
    ) external {
        require(!initialized, "Already initialized");
        require(_endDate > _startDate, "Invalid ICO period");
        require(_unitPrice > 0, "Invalid unit price");
        require(_minTokens > 0, "Invalid minimum tokens");

        initialized = true;
        owner = msg.sender;
        startDate = _startDate;
        endDate = _endDate;
        unitPrice = _unitPrice;
        minTokens = _minTokens;
    }

    function invest() external payable {
        require(initialized, "ICO not initialized");
        require(!finalized, "ICO already finalized");
        require(
            block.timestamp >= startDate && block.timestamp < endDate,
            "ICO is not active"
        );
        require(msg.value >= unitPrice, "Investment too small");
        require(msg.value % unitPrice == 0, "Investment must buy whole tokens");

        uint256 tokens = (msg.value / unitPrice) * 1 ether;
        if (investments[msg.sender] == 0) {
            investors.push(msg.sender);
        }

        investments[msg.sender] += msg.value;
        totalRaised += msg.value;

        emit InvestmentReceived(msg.sender, msg.value, tokens);
    }

    function finalizeICO() external {
        require(initialized, "ICO not initialized");
        require(msg.sender == owner, "Only owner");
        require(!finalized, "ICO already finalized");
        require(block.timestamp >= endDate, "ICO has not ended");

        finalized = true;
        successful = totalRaised / unitPrice >= minTokens;

        if (successful) {
            token = new ICOToken();
            for (uint256 i = 0; i < investors.length; i++) {
                address investor = investors[i];
                uint256 amount = (investments[investor] / unitPrice) * 1 ether;
                token.mint(investor, amount);
                emit TokensDistributed(investor, amount);
            }
        }

        emit ICOFinalized(successful, totalRaised);
    }

    function refund() external {
        require(finalized, "ICO not finalized");
        require(!successful, "ICO was successful");

        uint256 amount = investments[msg.sender];
        require(amount > 0, "Nothing to refund");

        investments[msg.sender] = 0;

        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "Refund failed");

        emit RefundClaimed(msg.sender, amount);
    }
}

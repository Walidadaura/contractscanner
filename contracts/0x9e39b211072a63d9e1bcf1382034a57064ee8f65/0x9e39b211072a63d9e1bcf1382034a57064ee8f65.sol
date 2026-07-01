// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract MyToken {
    string public name = "REJO";
    string public symbol = "RJO";
    uint8 public decimals = 18;
    uint256 public totalSupply;

    address public owner; // صاحب العقد

    // تخزين الرصيد لكل عنوان
    mapping(address => uint256) public balanceOf;

    // تخزين عدد العملات المسموح بها للتحويل
    mapping(address => mapping(address => uint256)) public allowance;

    // تخزين العناوين مع وقت القفل
    mapping(address => uint256) public lockedUntil;

    // الحد الأدنى للشراء
    uint256 public minPurchaseAmount;
    
    uint256 public tokenPrice = 0.01 ether; // سعر العملة بالـ ETHER

    // أحداث العقد
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Mint(address indexed to, uint256 amount);
    event Lock(address indexed account, uint256 unlockTime);
    event Airdrop(address indexed to, uint256 amount, uint256 unlockTime);
    event TokenPriceUpdated(uint256 newPrice); // حدث عند تحديث سعر العملة

    // مُنشئ العقد
    constructor() {
        owner = msg.sender;
        totalSupply = 100000000 * 10 ** uint256(decimals);
        balanceOf[msg.sender] = totalSupply;
    }

    // إضافة صلاحية الوصول إلى مالك العقد فقط
    modifier onlyOwner() {
        require(msg.sender == owner, "You are not the owner");
        _;
    }

    // وظيفة للتحويل بين العناوين
    function transfer(address to, uint256 amount) public returns (bool) {
        require(to != address(0), "Invalid address");
        require(balanceOf[msg.sender] >= amount, "Insufficient balance");
        require(canTransfer(msg.sender), "Tokens are locked");

        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;

        emit Transfer(msg.sender, to, amount);
        return true;
    }

    // وظيفة للموافقة على استخدام طرف ثالث للتحويل
    function approve(address spender, uint256 amount) public returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    // دالة لزيادة الموافقة
    function increaseAllowance(address spender, uint256 addedValue) public returns (bool) {
        allowance[msg.sender][spender] += addedValue;
        emit Approval(msg.sender, spender, allowance[msg.sender][spender]);
        return true;
    }

    // دالة لتقليل الموافقة
    function decreaseAllowance(address spender, uint256 subtractedValue) public returns (bool) {
        uint256 currentAllowance = allowance[msg.sender][spender];
        require(currentAllowance >= subtractedValue, "Decreased allowance below zero");
        allowance[msg.sender][spender] -= subtractedValue;
        emit Approval(msg.sender, spender, allowance[msg.sender][spender]);
        return true;
    }

    // وظيفة لتحويل العملات من حساب آخر
    function transferFrom(address from, address to, uint256 amount) public returns (bool) {
        require(from != address(0), "Invalid address");
        require(to != address(0), "Invalid address");
        require(balanceOf[from] >= amount, "Insufficient balance");
        require(allowance[from][msg.sender] >= amount, "Allowance exceeded");
        require(canTransfer(from), "Tokens are locked");

        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        allowance[from][msg.sender] -= amount;

        emit Transfer(from, to, amount);
        return true;
    }

    // دالة لقفل العملات لفترة محددة
    function lockTokens(address account, uint256 unlockTime) public onlyOwner {
        require(unlockTime > block.timestamp, "Unlock time must be in the future");
        require(unlockTime <= block.timestamp + 365 days, "Lock time too long"); // لا تسمح بالقفل لأكثر من سنة
        lockedUntil[account] = unlockTime;

        emit Lock(account, unlockTime);
    }

    // دالة للتحقق من حالة القفل
    function canTransfer(address sender) public view returns (bool) {
        if (lockedUntil[sender] > block.timestamp) {
            return false;
        }
        return true;
    }

    // وظيفة شراء العملات (تفرض الحد الأدنى للشراء)
    function buyTokens(uint256 amount) public payable {
        require(amount >= minPurchaseAmount, "Amount below minimum purchase");
        require(balanceOf[address(this)] >= amount, "Insufficient tokens available for purchase");

        uint256 cost = amount * tokenPrice;
        require(msg.value >= cost, "Insufficient funds");

        // تحديث الرصيد أولًا ثم إعادة الفائض
        balanceOf[address(this)] -= amount;
        balanceOf[msg.sender] += amount;

        // إعادة المبلغ الزائد (إن وجد) للمشتري
        if (msg.value > cost) {
            payable(msg.sender).transfer(msg.value - cost);
        }
    }

    // وظيفة لتحديد الحد الأدنى للشراء
    function setMinPurchaseAmount(uint256 amount) public onlyOwner {
        minPurchaseAmount = amount;
    }

    // وظيفة لإضافة عملات جديدة
    function mint(address to, uint256 amount) public onlyOwner {
        totalSupply += amount;
        balanceOf[to] += amount;

        emit Mint(to, amount);
    }

    // دالة للإيردروب مع قفل العملات لفترة
    function airdrop(address[] calldata recipients, uint256 amount, uint256 unlockTime) public onlyOwner {
        require(unlockTime > block.timestamp, "Unlock time must be in the future");
        require(amount > 0, "Amount must be greater than zero");

        uint256 totalAmount = amount * recipients.length;
        require(balanceOf[msg.sender] >= totalAmount, "Insufficient balance for airdrop");

        for (uint256 i = 0; i < recipients.length; i++) {
            address recipient = recipients[i];
            balanceOf[recipient] += amount;  // توزيع العملات
            lockedUntil[recipient] = unlockTime;  // قفل العملات لفترة معينة

            emit Airdrop(recipient, amount, unlockTime);  // حدث للإيردروب
        }

        // تقليل رصيد المالك بعد التوزيع
        balanceOf[msg.sender] -= totalAmount;
    }

    // دالة لإرجاع وقت القفل لحساب معين
    function getLockedUntil(address account) public view returns (uint256) {
        return lockedUntil[account];
    }

    // دالة لاستلام الأموال (يمكنك استخدامها لإرسال إيثير إلى العقد)
    receive() external payable {}

    // دالة لسحب الأموال من العقد (يمكن استخدامها من قبل المالك)
    function withdraw(uint256 amount) external onlyOwner {
        payable(owner).transfer(amount);
    }

    // دالة لتغيير سعر العملة
    function setTokenPrice(uint256 newPrice) public onlyOwner {
        tokenPrice = newPrice;
        emit TokenPriceUpdated(newPrice);
    }
}
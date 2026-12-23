import UIKit

final class ViewController: UIViewController {
    private let cat = CatView()
    private var skinButtons: [UIButton] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.97, green: 0.95, blue: 0.92, alpha: 1)

        let title = UILabel()
        title.text = "打字小猫"
        title.font = .systemFont(ofSize: 32, weight: .bold)
        title.textAlignment = .center

        let sub = UILabel()
        sub.text = "小猫趴在键盘上方，你打字它就跟着敲"
        sub.font = .systemFont(ofSize: 15)
        sub.textColor = .secondaryLabel
        sub.textAlignment = .center

        cat.translatesAutoresizingMaskIntoConstraints = false

        let skinRow = UIStackView()
        skinRow.axis = .horizontal; skinRow.spacing = 12; skinRow.distribution = .fillEqually
        for skin in CatSkin.allCases {
            let b = UIButton(type: .system)
            b.setTitle(skin.name, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
            b.layer.cornerRadius = 14
            b.heightAnchor.constraint(equalToConstant: 48).isActive = true
            b.addAction(UIAction { [weak self] _ in self?.pick(skin) }, for: .touchUpInside)
            skinButtons.append(b)
            skinRow.addArrangedSubview(b)
        }

        let test = UITextField()
        test.placeholder = "点这里试打字（先启用小猫键盘再长按地球键切换）"
        test.borderStyle = .roundedRect
        test.font = .systemFont(ofSize: 16)
        test.heightAnchor.constraint(equalToConstant: 48).isActive = true
        test.addTarget(self, action: #selector(typed), for: .editingChanged)

        let steps = UILabel()
        steps.numberOfLines = 0
        steps.font = .systemFont(ofSize: 16)
        steps.text = """
        启用键盘步骤：
        1、打开系统「设置」
        2、通用 → 键盘 → 键盘 → 添加新键盘
        3、选「打字小猫」
        4、点进「打字小猫」，打开「允许完全访问」（换皮肤同步要用，不开也能打字，只是皮肤可能不同步）
        5、去微信点输入框，长按键盘左下角地球键，切换到打字小猫

        说明：中文是简易拼音常用字候选，不是完整拼音输入法；打长句时点地球键切回系统拼音。iOS 不允许悬浮窗，所以小猫只能趴在键盘上方，不能飘在聊天界面上。
        """

        let stack = UIStackView(arrangedSubviews: [title, sub, cat, skinRow, test, steps])
        stack.axis = .vertical; stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            cat.heightAnchor.constraint(equalToConstant: 260)
        ])
        pick(CatStore.skin)
    }

    private func pick(_ skin: CatSkin) {
        CatStore.skin = skin
        cat.skin = skin
        for (i, b) in skinButtons.enumerated() {
            let on = i == skin.rawValue
            b.backgroundColor = on ? .systemOrange : .white
            b.setTitleColor(on ? .white : .label, for: .normal)
        }
    }

    @objc private func typed() { cat.keyTapped() }
}

import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../state/session_controller.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _server = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _invite = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _obscure = true;
  String _error = '';

  @override
  void dispose() {
    _server.dispose();
    _name.dispose();
    _password.dispose();
    _invite.dispose();
    super.dispose();
  }

  Future<void> _submit(SessionController session) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      if (_register) {
        await session.register(
          server: _server.text,
          name: _name.text,
          password: _password.text,
          invite: _invite.text,
        );
      } else {
        await session.login(
          server: _server.text,
          name: _name.text,
          password: _password.text,
        );
      }
      _password.clear();
      if (mounted) setState(() => _busy = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
        });
      }
    }
  }

  Future<void> _logout(SessionController session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('退出账号？'),
        content: const Text('退出后回到本机数据，账号数据仍保留在这台设备。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await session.logout();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('账号与同步'),
      ),
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
            children: [
              if (session.loggedIn)
                _LoggedIn(
                  session: session,
                  busy: _busy,
                  onCheck: () => session.checkSync(),
                  onCommit: () => session.commitSync(force: true),
                  onLogout: () => _logout(session),
                )
              else
                _LoginForm(
                  server: _server,
                  name: _name,
                  password: _password,
                  invite: _invite,
                  register: _register,
                  obscure: _obscure,
                  busy: _busy,
                  error: _error,
                  onToggleRegister: () => setState(() {
                    _register = !_register;
                    _error = '';
                  }),
                  onToggleObscure: () => setState(() => _obscure = !_obscure),
                  onSubmit: () => _submit(session),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _LoggedIn extends StatelessWidget {
  const _LoggedIn({
    required this.session,
    required this.busy,
    required this.onCheck,
    required this.onCommit,
    required this.onLogout,
  });

  final SessionController session;
  final bool busy;
  final VoidCallback onCheck;
  final VoidCallback onCommit;
  final VoidCallback onLogout;

  String _time(String? value) {
    final date = DateTime.tryParse(value ?? '');
    if (date == null) return '';
    final local = date.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.month}月${local.day}日 ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final account = session.account!;
    final sync = session.sync;
    final latest = sync.latest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  account.name.isEmpty ? '账' : account.name.characters.first,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentDeep,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      account.server,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.verified_user_outlined,
                color: AppColors.accent,
                size: 20,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          '同步指针',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: sync.status == 'synced'
                          ? AppColors.accentSoft
                          : AppColors.amberSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      sync.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: sync.status == 'synced'
                            ? AppColors.accentDeep
                            : AppColors.amber,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (busy)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                latest == null
                    ? '这个账号还没有同步记录。'
                    : '最近：${latest['deviceName'] ?? '设备'} · ${_time('${latest['at'] ?? ''}')}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              if (sync.error.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  sync.error,
                  style: const TextStyle(fontSize: 11, color: AppColors.danger),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: busy ? null : onCheck,
                      child: const Text('检查同步'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.blueFill,
                        foregroundColor: AppColors.accentDeep,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: AppColors.blueBorder),
                        ),
                      ),
                      onPressed: busy ? null : onCommit,
                      child: const Text('以本机为准'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '服务器只比对谁更新了，不搬运正文和文件。',
                style: TextStyle(fontSize: 10, color: AppColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.danger),
            minimumSize: const Size.fromHeight(44),
          ),
          onPressed: busy ? null : onLogout,
          child: const Text('退出账号'),
        ),
      ],
    );
  }
}

class _LoginForm extends StatelessWidget {
  const _LoginForm({
    required this.server,
    required this.name,
    required this.password,
    required this.invite,
    required this.register,
    required this.obscure,
    required this.busy,
    required this.error,
    required this.onToggleRegister,
    required this.onToggleObscure,
    required this.onSubmit,
  });

  final TextEditingController server;
  final TextEditingController name;
  final TextEditingController password;
  final TextEditingController invite;
  final bool register;
  final bool obscure;
  final bool busy;
  final String error;
  final VoidCallback onToggleRegister;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '登录或注册',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '不登录也能用，数据只在本机。登录后不同账号的数据分开保存。',
          style: TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: server,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '服务器地址',
            hintText: 'http://127.0.0.1:8730',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: name,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: '账号'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: password,
          obscureText: obscure,
          onSubmitted: (_) => onSubmit(),
          decoration: InputDecoration(
            labelText: '密码',
            suffixIcon: IconButton(
              tooltip: obscure ? '显示密码' : '隐藏密码',
              onPressed: onToggleObscure,
              icon: Icon(
                obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
        if (register) ...[
          const SizedBox(height: 12),
          TextField(
            controller: invite,
            decoration: const InputDecoration(
              labelText: '邀请码',
              hintText: '没有就留空',
            ),
          ),
        ],
        if (error.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            error,
            style: const TextStyle(fontSize: 12, color: AppColors.danger),
          ),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.blueFill,
              foregroundColor: AppColors.accentDeep,
              elevation: 0,
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: AppColors.blueBorder),
              ),
            ),
            onPressed: busy ? null : onSubmit,
            child: Text(busy ? '正在连接…' : (register ? '注册并登录' : '登录')),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: busy ? null : onToggleRegister,
            child: Text(register ? '已有账号，去登录' : '没有账号，去注册'),
          ),
        ),
      ],
    );
  }
}

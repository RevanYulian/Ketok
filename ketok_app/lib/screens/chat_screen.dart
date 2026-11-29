import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../services/ketok_order_repository.dart';
import '../widgets/ketok_colors.dart';
import 'app.dart';

class ChatScreen extends StatefulWidget {
  final String? initialMitraName;
  final String? initialServiceName;
  final String? initialMitraPhotoUrl;
  final int? initialOrderId;
  final int? initialMitraId;

  const ChatScreen({
    super.key,
    this.initialMitraName,
    this.initialServiceName,
    this.initialMitraPhotoUrl,
    this.initialOrderId,
    this.initialMitraId,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final _messageController = TextEditingController();
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  final _messageFocusNode = FocusNode();

  List<_Conversation> _conversations = [];
  bool _loadingConversations = true;
  String? _conversationsError;
  String _conversationsFingerprint = '';

  int _selectedConversation = 0;
  bool _showThreadOnMobile = false;
  String _searchQuery = '';
  int? _currentUserId;

  String? _activeStreamKey;
  int? _activeThreadPesananId;
  int? _activeThreadPartnerId;
  Stream<List<Map<String, dynamic>>>? _messagesStream;
  StreamController<List<Map<String, dynamic>>>? _messagesController;
  List<Map<String, dynamic>> _threadMessages = [];
  bool _hasLoadedActiveThread = false;
  String _threadFingerprint = '';

  RealtimeChannel? _realtimeChannel;
  Timer? _syncTimer;
  Timer? _realtimeDebounce;
  bool _syncInFlight = false;

  int? _editingMessageId;
  String? _editingOriginalText;

  Stream<List<Map<String, dynamic>>> _getStream(int pesananId, int partnerId) {
    final streamKey = pesananId > 0 ? 'order_$pesananId' : 'consultation_$partnerId';
    if (_messagesStream == null || _activeStreamKey != streamKey) {
      _messagesController?.close();
      _activeStreamKey = streamKey;
      _activeThreadPesananId = pesananId;
      _activeThreadPartnerId = partnerId;
      _threadMessages = [];
      _hasLoadedActiveThread = false;
      _threadFingerprint = '';

      late final StreamController<List<Map<String, dynamic>>> controller;
      controller = StreamController<List<Map<String, dynamic>>>.broadcast(
        onListen: () {
          if (_hasLoadedActiveThread && !controller.isClosed) {
            scheduleMicrotask(() {
              if (!controller.isClosed) {
                controller.add(_threadMessages);
              }
            });
          }
        },
      );
      _messagesController = controller;
      _messagesStream = controller.stream;
      Future.microtask(() => _fetchThreadMessages(scrollOnNewMessage: true));
    }
    return _messagesStream!;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _realtimeDebounce?.cancel();
    _realtimeChannel?.unsubscribe();
    _messagesController?.close();
    _messageController.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    _messageFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _subscribeRealtime(force: true);
      _syncLiveData(silent: true);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialMitraName != null || widget.initialOrderId != null) {
      _showThreadOnMobile = true;
      _selectedConversation = 0;
    }
    _loadChats();
    _syncTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _syncLiveData(silent: true),
    );
  }

  String _conversationsFingerprintOf(List<_Conversation> list) {
    return list
        .map(
          (c) =>
              '${c.pesananId}:${c.partnerId}:${c.lastMessage}:${c.time}:${c.unread}:${c.isStarred}:${c.name}:${c.order}',
        )
        .join('|');
  }

  String _threadFingerprintOf(List<Map<String, dynamic>> rows) {
    return rows
        .map(
          (m) =>
              '${m['id_chat']}:${m['pesan']}:${m['sudah_dibaca']}:${m['diedit']}:${m['diperbarui_pada']}:${m['dihapus_pengirim']}:${m['dihapus_penerima']}',
        )
        .join('|');
  }

  void _subscribeRealtime({bool force = false}) {
    final userId = _currentUserId;
    if (userId == null) return;
    if (!force && _realtimeChannel != null) return;

    _realtimeChannel?.unsubscribe();
    _realtimeChannel = Supabase.instance.client
        .channel('pelanggan_chat_realtime_$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'chat',
          callback: (payload) {
            if (!mounted) return;
            final newRec = payload.newRecord;
            final oldRec = payload.oldRecord;
            final senderNew = newRec['pengirim_id'];
            final receiverNew = newRec['penerima_id'];
            final senderOld = oldRec['pengirim_id'];
            final receiverOld = oldRec['penerima_id'];
            final hasIds = senderNew != null ||
                receiverNew != null ||
                senderOld != null ||
                receiverOld != null;
            final involvesMe = senderNew == userId ||
                receiverNew == userId ||
                senderOld == userId ||
                receiverOld == userId;
            if (hasIds && !involvesMe) return;
            _scheduleRealtimeSync();
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pesanan',
          callback: (payload) {
            if (!mounted) return;
            final newPelanggan = payload.newRecord['pelanggan_id'];
            final oldPelanggan = payload.oldRecord['pelanggan_id'];
            if ((newPelanggan != null || oldPelanggan != null) &&
                newPelanggan != userId &&
                oldPelanggan != userId) {
              return;
            }
            _scheduleRealtimeSync();
          },
        )
        .subscribe();
  }

  void _scheduleRealtimeSync() {
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(const Duration(milliseconds: 120), () {
      if (mounted) {
        _syncLiveData(silent: true);
      }
    });
  }

  Future<void> _syncLiveData({bool silent = true}) async {
    if (!mounted || _syncInFlight) return;
    _syncInFlight = true;
    try {
      await _fetchThreadMessages();
      await _loadChats(silent: silent);
    } finally {
      _syncInFlight = false;
    }
  }

  Future<void> _fetchThreadMessages({bool scrollOnNewMessage = false}) async {
    final pesananId = _activeThreadPesananId;
    final partnerId = _activeThreadPartnerId;
    final requestedKey = _activeStreamKey;
    final controller = _messagesController;
    final myId = _currentUserId;

    if (requestedKey == null || controller == null || controller.isClosed) {
      return;
    }
    if (myId == null) return;

    if ((pesananId == null || pesananId <= 0) &&
        (partnerId == null || partnerId <= 0)) {
      if (!mounted || _activeStreamKey != requestedKey || controller.isClosed) {
        return;
      }
      _hasLoadedActiveThread = true;
      _threadMessages = [];
      _threadFingerprint = '';
      controller.add(const []);
      return;
    }

    try {
      final client = Supabase.instance.client;
      final List<dynamic> rawRows;
      if (pesananId != null && pesananId > 0) {
        rawRows = await client
            .from('chat')
            .select()
            .eq('pesanan_id', pesananId)
            .order('dibuat_pada', ascending: true);
      } else {
        rawRows = await client
            .from('chat')
            .select()
            .isFilter('pesanan_id', null)
            .or(
              'and(pengirim_id.eq.$myId,penerima_id.eq.$partnerId),and(pengirim_id.eq.$partnerId,penerima_id.eq.$myId)',
            )
            .order('dibuat_pada', ascending: true);
      }

      if (!mounted || _activeStreamKey != requestedKey || controller.isClosed) {
        return;
      }

      final parsed = rawRows
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final visibleCountChanged = parsed.length > _threadMessages.length;
      final nextFingerprint = _threadFingerprintOf(parsed);
      final shouldEmit =
          !_hasLoadedActiveThread || nextFingerprint != _threadFingerprint;

      _hasLoadedActiveThread = true;
      _threadMessages = parsed;
      _threadFingerprint = nextFingerprint;

      if (shouldEmit) {
        controller.add(parsed);
        if (scrollOnNewMessage || visibleCountChanged) {
          _scrollToBottom();
        }
      }

      final isThreadVisible =
          MediaQuery.sizeOf(context).width >= 600 ||
          _showThreadOnMobile ||
          widget.initialMitraName != null ||
          widget.initialOrderId != null;
      final hasUnreadIncoming = isThreadVisible &&
          parsed.any(
            (m) =>
                !_isHiddenForMe(m, myId) &&
                m['pengirim_id'] != myId &&
                m['sudah_dibaca'] == false,
          );
      if (hasUnreadIncoming && _conversations.isNotEmpty) {
        final safeIdx = _selectedConversation.clamp(0, _conversations.length - 1);
        final activeConv = _conversations[safeIdx];
        if (activeConv.pesananId == (pesananId ?? 0) &&
            activeConv.partnerId == (partnerId ?? 0)) {
          _markAsRead(activeConv);
        }
      }
    } catch (_) {}
  }

  Future<void> _loadChats({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _loadingConversations = true;
        _conversationsError = null;
      });
    }

    final prevSelected =
        (_selectedConversation >= 0 &&
                _selectedConversation < _conversations.length)
            ? _conversations[_selectedConversation]
            : null;

    try {
      final list = await _fetchConversations();
      if (!mounted) return;
      _subscribeRealtime();

      int nextSelected = _selectedConversation;
      if (widget.initialOrderId == null &&
          widget.initialMitraId == null &&
          prevSelected != null) {
        final matchedIdx = list.indexWhere(
          (c) =>
              c.pesananId == prevSelected.pesananId &&
              c.partnerId == prevSelected.partnerId,
        );
        if (matchedIdx >= 0) {
          nextSelected = matchedIdx;
        } else if (list.isEmpty) {
          nextSelected = 0;
        } else if (nextSelected >= list.length) {
          nextSelected = list.length - 1;
        }
      } else if (list.isNotEmpty && nextSelected >= list.length) {
        nextSelected = 0;
      }

      final nextFingerprint = _conversationsFingerprintOf(list);
      if (!silent ||
          _loadingConversations ||
          _conversationsError != null ||
          nextFingerprint != _conversationsFingerprint ||
          nextSelected != _selectedConversation) {
        setState(() {
          _conversations = list;
          _conversationsFingerprint = nextFingerprint;
          _selectedConversation = nextSelected;
          _loadingConversations = false;
          _conversationsError = null;
        });
      }
    } catch (e) {
      if (!mounted || silent) return;
      setState(() {
        _loadingConversations = false;
        _conversationsError = e.toString();
      });
    }
  }

  bool _isHiddenForMe(Map<String, dynamic> message, int? myId) {
    if (myId == null) return false;
    return (message['pengirim_id'] == myId &&
            message['dihapus_pengirim'] == true) ||
        (message['penerima_id'] == myId &&
            message['dihapus_penerima'] == true);
  }

  DateTime? _parseServerTimestamp(dynamic raw) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty) return null;
    final hasTz = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(text);
    final parsed = DateTime.tryParse(hasTz ? text : '${text}Z');
    return parsed?.toLocal();
  }

  String _formatMessageTime(DateTime? dt) {
    if (dt == null) return 'Baru saja';
    final local = dt.toLocal();
    final now = DateTime.now();
    final isToday = local.year == now.year && local.month == now.month && local.day == now.day;
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');

    if (isToday) return '$hour:$minute';

    final yesterday = now.subtract(const Duration(days: 1));
    final isYesterday = local.year == yesterday.year && local.month == yesterday.month && local.day == yesterday.day;
    if (isYesterday) return 'Kemarin $hour:$minute';

    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    return '${local.day} ${months[local.month - 1]} $hour:$minute';
  }

  Future<List<_Conversation>> _fetchConversations() async {
    final client = Supabase.instance.client;
    final authUser = client.auth.currentUser;
    if (authUser == null) return [];

    try {
      final userRow = await client
          .from('users')
          .select('id_user')
          .or('auth_uid.eq.${authUser.id}${authUser.email != null ? ',email.eq.${authUser.email}' : ''}')
          .maybeSingle();

      if (userRow == null) return [];
      final myId = userRow['id_user'] as int;
      _currentUserId = myId;

      final orders = await KetokOrderRepository().getOrders(
        includeDeletedHistory: true,
      );
      final validOrders = orders
          .where((o) =>
              o.mitraId != null &&
              o.id != null &&
              !o.chatDihapusPelanggan)
          .toList();
      final orderIds = validOrders.map((o) => o.id!).toList();

      final lastMessageMap = <int, Map<String, dynamic>>{};
      if (orderIds.isNotEmpty) {
        try {
          final messages = await client
              .from('chat')
              .select(
                'pesanan_id, pesan, dibuat_pada, pengirim_id, penerima_id, sudah_dibaca, dihapus_pengirim, dihapus_penerima',
              )
              .inFilter('pesanan_id', orderIds)
              .order('dibuat_pada', ascending: false);

          for (final m in messages) {
            if (_isHiddenForMe(m, myId)) continue;
            final pid = m['pesanan_id'] as int;
            if (!lastMessageMap.containsKey(pid)) {
              lastMessageMap[pid] = Map<String, dynamic>.from(m);
            }
          }
        } catch (_) {}
      }

      final list = <_Conversation>[];
      for (final order in validOrders) {
        final lastMsg = lastMessageMap[order.id!];
        // Hanya tampilkan di daftar chat jika salah satu pihak sudah memulai percakapan
        if (lastMsg == null) continue;
        final lastDt = _parseServerTimestamp(lastMsg['dibuat_pada']);
        final timeStr = _formatMessageTime(lastDt);
        final lastText = lastMsg['pesan'] as String;

        final unread = (lastMsg['pengirim_id'] != myId &&
                lastMsg['sudah_dibaca'] == false)
            ? 1
            : 0;

        list.add(
          _Conversation(
            pesananId: order.id!,
            partnerId: order.mitraId!,
            name: order.mitraName,
            photoUrl: order.mitraPhotoUrl,
            order: order.title,
            orderId: order.invoice,
            lastMessage: lastText,
            time: timeStr,
            unread: unread,
            isStarred: order.chatDibintangiPelanggan,
            lastActivityAt: lastDt,
          ),
        );
      }

      final starredConsultPartners = <int>{};
      try {
        final starRows = await client
            .from('chat_bintang')
            .select('partner_id')
            .eq('user_id', myId);
        for (final row in starRows) {
          final p = row['partner_id'];
          if (p is int) starredConsultPartners.add(p);
        }
      } catch (_) {}

      // Muat percakapan pra-pesanan (pesanan_id is null / konsultasi langsung)
      try {
        final consultMsgs = await client
            .from('chat')
            .select(
              'pesanan_id, pesan, dibuat_pada, pengirim_id, penerima_id, sudah_dibaca, dihapus_pengirim, dihapus_penerima',
            )
            .isFilter('pesanan_id', null)
            .or('pengirim_id.eq.$myId,penerima_id.eq.$myId')
            .order('dibuat_pada', ascending: false);

        final consultPartnerIds = <int>{};
        final consultLastMsg = <int, Map<String, dynamic>>{};
        for (final m in consultMsgs) {
          if (_isHiddenForMe(m, myId)) continue;
          final pid = m['pengirim_id'] == myId ? m['penerima_id'] as int : m['pengirim_id'] as int;
          consultPartnerIds.add(pid);
          if (!consultLastMsg.containsKey(pid)) {
            consultLastMsg[pid] = Map<String, dynamic>.from(m);
          }
        }

        if (consultPartnerIds.isNotEmpty) {
          final partners = await client
              .from('users')
              .select('id_user, nama, foto_profil')
              .inFilter('id_user', consultPartnerIds.toList());

          final partnerMap = {for (final p in partners) p['id_user'] as int: p};

          for (final pid in consultPartnerIds) {
            final pInfo = partnerMap[pid];
            final lastM = consultLastMsg[pid];
            if (lastM == null) continue;
            final lastDt = _parseServerTimestamp(lastM['dibuat_pada']);
            final timeStr = _formatMessageTime(lastDt);
            final lastText = lastM['pesan'] as String;
            final unread = (lastM['pengirim_id'] != myId && lastM['sudah_dibaca'] == false) ? 1 : 0;

            list.add(
              _Conversation(
                pesananId: 0,
                partnerId: pid,
                name: pInfo?['nama'] as String? ?? 'Mitra Ketok',
                photoUrl: pInfo?['foto_profil'] as String?,
                order: 'Konsultasi Layanan',
                orderId: 'Pra-Pesanan',
                lastMessage: lastText,
                time: timeStr,
                unread: unread,
                isStarred: starredConsultPartners.contains(pid),
                lastActivityAt: lastDt,
              ),
            );
          }
        }
      } catch (_) {}

      list.sort((a, b) {
        if (a.isStarred != b.isStarred) return a.isStarred ? -1 : 1;
        final aTime = a.lastActivityAt;
        final bTime = b.lastActivityAt;
        if (aTime != null && bTime != null) return bTime.compareTo(aTime);
        if (bTime != null) return 1;
        if (aTime != null) return -1;
        return b.pesananId.compareTo(a.pesananId);
      });

      if (widget.initialOrderId != null) {
        final existingIndex = list.indexWhere((c) => c.pesananId == widget.initialOrderId);
        if (existingIndex >= 0) {
          _selectedConversation = existingIndex;
        } else if (widget.initialMitraId != null) {
          list.insert(
            0,
            _Conversation(
              pesananId: widget.initialOrderId!,
              partnerId: widget.initialMitraId!,
              name: widget.initialMitraName ?? 'Mitra Ketok',
              photoUrl: widget.initialMitraPhotoUrl,
              order: widget.initialServiceName ?? 'Layanan Ketok',
              orderId: '#KTK-${widget.initialOrderId}',
              lastMessage: 'Mulai percakapan dengan mitra...',
              time: 'Baru saja',
              unread: 0,
            ),
          );
          _selectedConversation = 0;
        }
      } else if (widget.initialMitraId != null) {
        final existingIndex = list.indexWhere((c) => c.partnerId == widget.initialMitraId && c.pesananId == 0);
        if (existingIndex >= 0) {
          _selectedConversation = existingIndex;
        } else {
          list.insert(
            0,
            _Conversation(
              pesananId: 0,
              partnerId: widget.initialMitraId!,
              name: widget.initialMitraName ?? 'Mitra Ketok',
              photoUrl: widget.initialMitraPhotoUrl,
              order: widget.initialServiceName ?? 'Konsultasi Layanan',
              orderId: 'Pra-Pesanan',
              lastMessage: 'Mulai konsultasi dengan mitra...',
              time: 'Baru saja',
              unread: 0,
            ),
          );
          _selectedConversation = 0;
        }
      } else if (widget.initialMitraName != null && list.isEmpty) {
        list.add(
          _Conversation(
            pesananId: 0,
            partnerId: 0,
            name: widget.initialMitraName!,
            photoUrl: widget.initialMitraPhotoUrl,
            order: widget.initialServiceName ?? 'Konsultasi Jasa',
            orderId: '',
            lastMessage: 'Halo, ada yang bisa dibantu?',
            time: 'Baru saja',
            unread: 0,
          ),
        );
        _selectedConversation = 0;
      }

      return list;
    } catch (_) {
      return [];
    }
  }

  void _startEditing(int messageId, String currentText) {
    setState(() {
      _editingMessageId = messageId;
      _editingOriginalText = currentText;
      _messageController.text = currentText;
      _messageController.selection = TextSelection.fromPosition(
        TextPosition(offset: currentText.length),
      );
    });
    _messageFocusNode.requestFocus();
  }

  void _cancelEditing() {
    if (_editingMessageId == null) return;
    setState(() {
      _editingMessageId = null;
      _editingOriginalText = null;
      _messageController.clear();
    });
  }

  Future<void> _sendMessage(_Conversation conversation) async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final editId = _editingMessageId;
    if (editId != null) {
      _messageController.clear();
      setState(() {
        _editingMessageId = null;
        _editingOriginalText = null;
      });
      try {
        await Supabase.instance.client
            .from('chat')
            .update({
              'pesan': text,
              'diedit': true,
              'diperbarui_pada': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id_chat', editId);
        await _syncLiveData(silent: true);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Gagal mengedit pesan: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
      return;
    }

    if (_currentUserId == null) {
      final client = Supabase.instance.client;
      final authUser = client.auth.currentUser;
      if (authUser != null) {
        try {
          final userRow = await client
              .from('users')
              .select('id_user')
              .or('auth_uid.eq.${authUser.id}${authUser.email != null ? ',email.eq.${authUser.email}' : ''}')
              .maybeSingle();
          if (userRow != null) {
            _currentUserId = userRow['id_user'] as int;
            _subscribeRealtime();
          }
        } catch (_) {}
      }
    }

    if (_currentUserId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sesi pengguna tidak valid. Silakan masuk kembali.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    if (conversation.partnerId == 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Mitra belum ditentukan untuk percakapan ini.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return;
    }

    _messageController.clear();

    try {
      final client = Supabase.instance.client;
      final insertData = <String, dynamic>{
        'pengirim_id': _currentUserId,
        'penerima_id': conversation.partnerId,
        'pesan': text,
      };
      if (conversation.pesananId > 0) {
        insertData['pesanan_id'] = conversation.pesananId;
      }

      await client.from('chat').insert(insertData);
      if (conversation.pesananId > 0) {
        try {
          await client
              .from('pesanan')
              .update({
                'chat_dihapus_pelanggan': false,
                'chat_dihapus_mitra': false,
              })
              .eq('id_pesanan', conversation.pesananId);
        } catch (_) {}
      }

      await _syncLiveData(silent: true);
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengirim pesan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _markAsRead(_Conversation conversation) async {
    if (_currentUserId == null) return;
    try {
      final client = Supabase.instance.client;
      if (conversation.pesananId > 0) {
        await client
            .from('chat')
            .update({'sudah_dibaca': true})
            .eq('pesanan_id', conversation.pesananId)
            .eq('penerima_id', _currentUserId!)
            .eq('sudah_dibaca', false);
      } else {
        await client
            .from('chat')
            .update({'sudah_dibaca': true})
            .isFilter('pesanan_id', null)
            .eq('pengirim_id', conversation.partnerId)
            .eq('penerima_id', _currentUserId!)
            .eq('sudah_dibaca', false);
      }
      await _loadChats(silent: true);
    } catch (_) {}
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  List<_Conversation> _getFilteredConversations(List<_Conversation> conversations) {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return conversations;
    return conversations
        .where(
          (c) =>
              c.name.toLowerCase().contains(query) ||
              c.order.toLowerCase().contains(query),
        )
        .toList();
  }

  void _handleBack() {
    if (widget.initialMitraName != null || widget.initialOrderId != null) {
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
        return;
      }
    }
    if (_showThreadOnMobile) {
      setState(() => _showThreadOnMobile = false);
    } else if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDirectChat = widget.initialMitraName != null || widget.initialOrderId != null;
    final bool canPopDirectly = isDirectChat || !_showThreadOnMobile;

    return PopScope(
      canPop: canPopDirectly,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_showThreadOnMobile) {
          setState(() => _showThreadOnMobile = false);
        }
      },
      child: Scaffold(
        backgroundColor: KetokColors.background,
        body: SafeArea(
          child: KetokResponsiveContent(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final bool isDesktop = constraints.maxWidth >= 900;
                final bool isTablet =
                    constraints.maxWidth >= 600 && constraints.maxWidth < 900;
                final bool isWide = isDesktop || isTablet;
                final bool showTopBar = isWide || !_showThreadOnMobile;

                return Column(
                  children: [
                    if (showTopBar) const KetokScreenHeader(),
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          if (_loadingConversations && _conversations.isEmpty) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (_conversationsError != null &&
                              _conversations.isEmpty) {
                            return Center(
                              child: Text(
                                'Error loading chats:\n$_conversationsError',
                                style: const TextStyle(color: Colors.red),
                                textAlign: TextAlign.center,
                              ),
                            );
                          }
                          final conversations = _conversations;

                          if (isDesktop) {
                            return Row(
                              children: [
                                SizedBox(
                                  width: 320,
                                  child: _buildConversationsList(conversations),
                                ),
                                const VerticalDivider(
                                  width: 1,
                                  color: KetokColors.border,
                                ),
                                Expanded(
                                  child: _buildThread(conversations),
                                ),
                              ],
                            );
                          }

                          if (isTablet) {
                            return Row(
                              children: [
                                SizedBox(
                                  width: 280,
                                  child: _buildConversationsList(
                                    conversations,
                                    compact: true,
                                  ),
                                ),
                                const VerticalDivider(
                                  width: 1,
                                  color: KetokColors.border,
                                ),
                                Expanded(
                                  child: _buildThread(
                                    conversations,
                                    compact: true,
                                  ),
                                ),
                              ],
                            );
                          }

                          if (_showThreadOnMobile) {
                            return _buildThread(
                              conversations,
                              showBackButton: true,
                            );
                          }
                          return _buildConversationsList(conversations);
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConversationsList(
    List<_Conversation> conversations, {
    bool compact = false,
  }) {
    final filtered = _getFilteredConversations(conversations);
    final l10n = context.l10n;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 12 : 16,
            10,
            compact ? 12 : 16,
            10,
          ),
          child: TextField(
            controller: _searchController,
            onChanged: (val) => setState(() => _searchQuery = val),
            decoration: InputDecoration(
              hintText: l10n.isIndonesian
                  ? 'Cari percakapan...'
                  : 'Search conversation...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: KetokColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: KetokColors.border),
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _syncLiveData(silent: true),
            color: KetokColors.primary,
            child: filtered.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.forum_outlined,
                              size: 48,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              l10n.isIndonesian
                                  ? 'Belum ada percakapan aktif'
                                  : 'No active conversations',
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final conv = filtered[index];
                      final isSelected = _selectedConversation == index;
                      return _buildConversationTile(
                        conv,
                        isSelected,
                        () {
                          setState(() {
                            _selectedConversation = index;
                            _showThreadOnMobile = true;
                            _editingMessageId = null;
                            _editingOriginalText = null;
                            _messageController.clear();
                          });
                        },
                        onLongPress: () => _showConversationActions(conv),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildConversationTile(
    _Conversation conversation,
    bool isSelected,
    VoidCallback onTap, {
    VoidCallback? onLongPress,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? KetokColors.primary.withValues(alpha: 0.08) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              _Avatar(name: conversation.name, photoUrl: conversation.photoUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  conversation.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (conversation.isStarred) ...[
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.star_rounded,
                                  size: 15,
                                  color: Color(0xFFF59E0B),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          conversation.time,
                          style: const TextStyle(
                            fontSize: 11,
                            color: KetokColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${conversation.order} • ${conversation.orderId}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: KetokColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      conversation.lastMessage,
                      style: const TextStyle(
                        fontSize: 12,
                        color: KetokColors.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (conversation.unread > 0) ...[
                const SizedBox(width: 8),
                Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: KetokColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${conversation.unread}',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThread(
    List<_Conversation> conversations, {
    bool showBackButton = false,
    bool compact = false,
  }) {
    if (conversations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showBackButton)
                Align(
                  alignment: Alignment.topLeft,
                  child: IconButton(
                    onPressed: _handleBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip: 'Kembali',
                  ),
                ),
              const SizedBox(height: 20),
              Icon(Icons.forum_outlined, size: 54, color: Colors.grey.shade400),
              const SizedBox(height: 16),
              Text(
                widget.initialOrderId != null
                    ? 'Mitra belum ditentukan untuk pesanan ini.'
                    : 'Belum ada percakapan aktif.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final validIndex = _selectedConversation < conversations.length ? _selectedConversation : 0;
    if (_selectedConversation != validIndex) {
      _selectedConversation = validIndex;
    }

    final conversation = conversations[validIndex];
    if (conversation.unread > 0) {
      _markAsRead(conversation);
    }

    return Column(
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(compact ? 0 : 4, 8, compact ? 0 : 4, 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: KetokColors.border)),
          ),
          child: Row(
            children: [
              if (showBackButton)
                IconButton(
                  onPressed: _handleBack,
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: 'Kembali',
                ),
              _Avatar(name: conversation.name, photoUrl: conversation.photoUrl),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      conversation.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    Text(
                      '${conversation.order} ${conversation.orderId}',
                      style: const TextStyle(
                        color: KetokColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, color: KetokColors.textMuted),
                onSelected: (value) {
                  if (value == 'clear') {
                    _clearConversationChat(conversation);
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem<String>(
                    value: 'clear',
                    child: Row(
                      children: [
                        const Icon(Icons.delete_sweep_outlined, color: Colors.red, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          context.l10n.isIndonesian ? 'Hapus Chat' : 'Delete Chat',
                          style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _getStream(conversation.pesananId, conversation.partnerId),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Terjadi kendala memuat pesan:\n${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ),
                );
              }

              final rawMessages = (snapshot.data ?? [])
                  .where((m) => !_isHiddenForMe(m, _currentUserId))
                  .toList();
              final messages = conversation.pesananId > 0
                  ? rawMessages.where((m) => m['pesanan_id'] == conversation.pesananId).toList()
                  : rawMessages.where((m) {
                      final pId = m['pesanan_id'];
                      final isNoOrder = pId == null || pId == 0;
                      final sender = m['pengirim_id'];
                      final receiver = m['penerima_id'];
                      final matchesPair = (sender == _currentUserId && receiver == conversation.partnerId) ||
                                          (sender == conversation.partnerId && receiver == _currentUserId);
                      return isNoOrder && matchesPair;
                    }).toList();
              if (messages.isEmpty) {
                return RefreshIndicator(
                  onRefresh: () => _syncLiveData(silent: true),
                  color: KetokColors.primary,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.chat_bubble_outline_rounded, size: 48, color: Colors.grey.shade400),
                              const SizedBox(height: 12),
                              const Text(
                                'Belum ada percakapan untuk pesanan ini',
                                style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Kirim pesan sekarang untuk berkoordinasi langsung dengan teknisi.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              _scrollToBottom();

              return RefreshIndicator(
                onRefresh: () => _syncLiveData(silent: true),
                color: KetokColors.primary,
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final m = messages[index];
                    final isMe = m['pengirim_id'] == _currentUserId;
                    final text = m['pesan'] as String? ?? '';
                    final isEdited = m['diedit'] == true;
                    final time = _formatMessageTime(_parseServerTimestamp(m['dibuat_pada']));

                    return _buildMessageBubble(m, text, isMe, time, isEdited: isEdited);
                  },
                ),
              );
            },
          ),
        ),
        _buildComposer(conversation),
      ],
    );
  }

  Future<void> _deleteMessage(int messageId) async {
    final isIndo = context.l10n.isIndonesian;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isIndo ? 'Hapus Pesan?' : 'Delete Message?',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Text(
          isIndo
              ? 'Pesan yang dihapus akan hilang dari percakapan ini.'
              : 'Deleted messages will be removed from this conversation.',
          style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isIndo ? 'Batal' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            child: Text(isIndo ? 'Hapus' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (_editingMessageId == messageId) {
      _cancelEditing();
    }

    try {
      await Supabase.instance.client.from('chat').delete().eq('id_chat', messageId);
      await _syncLiveData(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isIndo ? 'Gagal menghapus pesan: $e' : 'Failed to delete message: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _toggleConversationStar(_Conversation conversation) async {
    final isIndo = context.l10n.isIndonesian;
    final nextStar = !conversation.isStarred;
    try {
      final client = Supabase.instance.client;
      if (conversation.pesananId > 0) {
        await client
            .from('pesanan')
            .update({'chat_dibintangi_pelanggan': nextStar})
            .eq('id_pesanan', conversation.pesananId);
      } else if (_currentUserId != null && conversation.partnerId > 0) {
        if (nextStar) {
          await client.from('chat_bintang').upsert({
            'user_id': _currentUserId,
            'partner_id': conversation.partnerId,
          });
        } else {
          await client
              .from('chat_bintang')
              .delete()
              .eq('user_id', _currentUserId!)
              .eq('partner_id', conversation.partnerId);
        }
      }
      if (!mounted) return;
      _loadChats();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextStar
                ? (isIndo ? 'Chat ditandai bintang.' : 'Chat starred.')
                : (isIndo ? 'Bintang chat dihapus.' : 'Chat star removed.'),
          ),
          backgroundColor: const Color(0xFF0F172A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo
                ? 'Gagal memperbarui bintang chat: $e'
                : 'Failed to update chat star: $e',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showConversationActions(_Conversation conversation) {
    final isIndo = context.l10n.isIndonesian;
    final isStarred = conversation.isStarred;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${conversation.name} • ${conversation.order}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: Icon(
                  isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: const Color(0xFFF59E0B),
                ),
                title: Text(
                  isStarred
                      ? (isIndo ? 'Hapus Bintang' : 'Remove Star')
                      : (isIndo ? 'Bintangi Chat' : 'Star Chat'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _toggleConversationStar(conversation);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFDC2626),
                ),
                title: Text(
                  isIndo ? 'Hapus Chat' : 'Delete Chat',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFDC2626),
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _clearConversationChat(conversation);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _clearConversationChat(_Conversation conversation) async {
    final isIndo = context.l10n.isIndonesian;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isIndo ? 'Hapus Chat?' : 'Delete Chat?',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Text(
          isIndo
              ? 'Percakapan dengan ${conversation.name} dan seluruh riwayat chat akan dihapus dari daftar chat Anda.'
              : 'This conversation with ${conversation.name} and its chat history will be removed from your chat list.',
          style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isIndo ? 'Batal' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            child: Text(isIndo ? 'Hapus Chat' : 'Delete Chat'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    _cancelEditing();

    try {
      final client = Supabase.instance.client;
      final myId = _currentUserId;
      if (conversation.pesananId > 0) {
        if (myId != null) {
          await client
              .from('chat')
              .update({'dihapus_pengirim': true})
              .eq('pesanan_id', conversation.pesananId)
              .eq('pengirim_id', myId);
          await client
              .from('chat')
              .update({'dihapus_penerima': true})
              .eq('pesanan_id', conversation.pesananId)
              .eq('penerima_id', myId);
        }
        await client
            .from('pesanan')
            .update({'chat_dihapus_pelanggan': true})
            .eq('id_pesanan', conversation.pesananId);
      } else if (myId != null && conversation.partnerId > 0) {
        await client
            .from('chat')
            .update({'dihapus_pengirim': true})
            .isFilter('pesanan_id', null)
            .eq('pengirim_id', myId)
            .eq('penerima_id', conversation.partnerId);
        await client
            .from('chat')
            .update({'dihapus_penerima': true})
            .isFilter('pesanan_id', null)
            .eq('pengirim_id', conversation.partnerId)
            .eq('penerima_id', myId);
      }

      if (!mounted) return;
      _activeStreamKey = null;
      _activeThreadPesananId = null;
      _activeThreadPartnerId = null;
      _messagesStream = null;
      _messagesController?.close();
      _messagesController = null;
      _threadMessages = [];
      _hasLoadedActiveThread = false;
      _threadFingerprint = '';
      final isDirectChat =
          widget.initialMitraName != null || widget.initialOrderId != null;
      if (isDirectChat && Navigator.canPop(context)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isIndo ? 'Chat berhasil dihapus.' : 'Chat deleted.',
            ),
            backgroundColor: const Color(0xFF0F172A),
          ),
        );
        Navigator.pop(context);
        return;
      }

      setState(() {
        _showThreadOnMobile = false;
        _selectedConversation = 0;
      });
      _loadChats();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo ? 'Chat berhasil dihapus.' : 'Chat deleted.',
          ),
          backgroundColor: const Color(0xFF0F172A),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isIndo ? 'Gagal menghapus chat: $e' : 'Failed to delete chat: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showMessageActions(Map<String, dynamic> message, bool isMe) {
    final isIndo = context.l10n.isIndonesian;
    final rawId = message['id_chat'];
    final messageId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
    final text = message['pesan'] as String? ?? '';

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (text.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (isMe && messageId != null)
                ListTile(
                  leading: const Icon(Icons.edit_outlined, color: Color(0xFF0F172A)),
                  title: Text(
                    isIndo ? 'Edit Pesan' : 'Edit Message',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _startEditing(messageId, text);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: Color(0xFF475569)),
                title: Text(
                  isIndo ? 'Salin Pesan' : 'Copy Message',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await Clipboard.setData(ClipboardData(text: text));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(isIndo ? 'Pesan disalin.' : 'Message copied.'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
              ),
              if (isMe && messageId != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                  title: Text(
                    isIndo ? 'Hapus Pesan' : 'Delete Message',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _deleteMessage(messageId);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(
    Map<String, dynamic> message,
    String text,
    bool isMe,
    String time, {
    bool isEdited = false,
  }) {
    final isIndo = context.l10n.isIndonesian;
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onTap: isMe ? () => _showMessageActions(message, isMe) : null,
        onLongPress: () => _showMessageActions(message, isMe),
        onSecondaryTap: () => _showMessageActions(message, isMe),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 290),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 8),
          decoration: BoxDecoration(
            color: isMe ? KetokColors.primary : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isMe ? 16 : 4),
              bottomRight: Radius.circular(isMe ? 4 : 16),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  text,
                  style: TextStyle(
                    color: isMe ? Colors.white : KetokColors.text,
                    height: 1.35,
                    fontSize: 13.5,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isEdited) ...[
                    Text(
                      isIndo ? 'diedit • ' : 'edited • ',
                      style: TextStyle(
                        color: isMe ? Colors.white70 : KetokColors.textMuted,
                        fontSize: 10,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                  Text(
                    time,
                    style: TextStyle(
                      color: isMe ? Colors.white70 : KetokColors.textMuted,
                      fontSize: 10,
                    ),
                  ),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.done_all_rounded,
                      size: 13,
                      color: Colors.white70,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposer(_Conversation conversation) {
    final isIndo = context.l10n.isIndonesian;
    final isEditing = _editingMessageId != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isEditing)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border(
                left: BorderSide(color: KetokColors.primary, width: 3),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.edit_outlined, size: 16, color: KetokColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isIndo ? 'Mengedit pesan' : 'Editing message',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: KetokColors.primary,
                        ),
                      ),
                      Text(
                        _editingOriginalText ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _cancelEditing,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  tooltip: isIndo ? 'Batal edit' : 'Cancel edit',
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _messageController,
                  focusNode: _messageFocusNode,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(conversation),
                  decoration: InputDecoration(
                    hintText: isEditing
                        ? (isIndo ? 'Ubah pesan Anda...' : 'Edit your message...')
                        : (isIndo
                            ? 'Tulis pesan untuk mitra...'
                            : 'Type a message for partner...'),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: const BorderSide(color: KetokColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: const BorderSide(color: KetokColors.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: () => _sendMessage(conversation),
                style: IconButton.styleFrom(
                  backgroundColor: KetokColors.primary,
                  foregroundColor: Colors.white,
                  fixedSize: const Size(46, 46),
                ),
                icon: Icon(
                  isEditing ? Icons.check_rounded : Icons.send_rounded,
                  size: 20,
                ),
                tooltip: isEditing
                    ? (isIndo ? 'Simpan perubahan' : 'Save changes')
                    : (isIndo ? 'Kirim pesan' : 'Send message'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  final String name;
  final String? photoUrl;

  const _Avatar({required this.name, this.photoUrl});

  @override
  Widget build(BuildContext context) {
    final validUrl = (photoUrl != null && photoUrl!.startsWith('http')) ? photoUrl : null;
    return CircleAvatar(
      radius: 20,
      backgroundColor: KetokColors.surfaceLow,
      backgroundImage: validUrl != null ? NetworkImage(validUrl) : null,
      child: validUrl == null
          ? Text(
              name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
              style: const TextStyle(
                color: KetokColors.primary,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            )
          : null,
    );
  }
}

class _Conversation {
  final int pesananId;
  final int partnerId;
  final String name;
  final String? photoUrl;
  final String order;
  final String orderId;
  final String lastMessage;
  final String time;
  final int unread;
  final bool isStarred;
  final DateTime? lastActivityAt;

  _Conversation({
    required this.pesananId,
    required this.partnerId,
    required this.name,
    this.photoUrl,
    required this.order,
    required this.orderId,
    required this.lastMessage,
    required this.time,
    this.unread = 0,
    this.isStarred = false,
    this.lastActivityAt,
  });
}

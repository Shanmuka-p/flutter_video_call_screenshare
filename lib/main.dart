import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:random_string/random_string.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_toastr/flutter_toastr.dart';
import 'package:clipboard/clipboard.dart';

// IMPORTANT: You must generate your own firebase_options.dart file
// by running `flutterfire configure` in your project root.

 const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyA54ZHUx0m-SjflmY6jrbrOB_-OssqB97U',
    appId: '1:883039246580:android:ff1ba411c5cbff7199a6a1',
    messagingSenderId: '883039246580',
    projectId: 'flutter-video-call-screenshare',
    storageBucket: 'flutter-video-call-screenshare.firebasestorage.app',
  );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Video Call & Screen Share',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}


class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _roomCodeController = TextEditingController();

  @override
  void dispose() {
    _roomCodeController.dispose();
    super.dispose();
  }
  
  void _createRoom() {
    final String roomId = randomAlphaNumeric(8);
     Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CallScreen(roomId: roomId, isCreator: true),
      ),
    );
  }
  
  void _joinRoom() {
     if (_roomCodeController.text.isNotEmpty) {
       Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CallScreen(roomId: _roomCodeController.text, isCreator: false),
        ),
      );
    } else {
      if (!mounted) return;
       FlutterToastr.show("Please enter a room code", context);
    }
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: const Text('Video Call & Screen Share'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Text(
                'Create or Join a Room',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 40),
              ElevatedButton.icon(
                onPressed: _createRoom,
                icon: const Icon(Icons.video_call),
                label: const Text('Create New Room'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                ),
              ),
              const SizedBox(height: 20),
              const Text('OR', style: TextStyle(fontSize: 16)),
              const SizedBox(height: 20),
              TextField(
                controller: _roomCodeController,
                decoration: const InputDecoration(
                  labelText: 'Enter Room Code',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _joinRoom,
                icon: const Icon(Icons.group_add),
                label: const Text('Join Room'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class CallScreen extends StatefulWidget {
  final String roomId;
  final bool isCreator;

  const CallScreen({super.key, required this.roomId, required this.isCreator});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();

  bool _isCameraOn = true;
  bool _isMicOn = true;
  bool _isConnected = false;
  bool _isScreenSharing = false;

  @override
  void initState() {
    super.initState();
    _initRenderersAndConnection();
  }

  Future<void> _initRenderersAndConnection() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    await _createPeerConnection();

    if(widget.isCreator) {
      _createOffer();
    } else {
      _listenForOffer();
    }
  }

  Future<void> _createPeerConnection() async {
    final Map<String, dynamic> configuration = {
      'iceServers': [
        {'urls': ['stun:stun1.l.google.com:19302', 'stun:stun2.l.google.com:19302']}
      ]
    };
    
    _peerConnection = await createPeerConnection(configuration);

    _localStream = await navigator.mediaDevices.getUserMedia({
      'video': true,
      'audio': true,
    });

    _localRenderer.srcObject = _localStream;

    _localStream?.getTracks().forEach((track) {
      _peerConnection?.addTrack(track, _localStream!);
    });

    _peerConnection?.onTrack = (RTCTrackEvent event) {
      _remoteStream = event.streams[0];
      _remoteRenderer.srcObject = _remoteStream;
      setState(() {
        _isConnected = true;
      });
    };
    setState(() {});
  }

  Future<void> _createOffer() async {
    if (_peerConnection == null) {
      return;
    }

    DocumentReference roomRef = _firestore.collection('rooms').doc(widget.roomId);

    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      roomRef.collection('callerCandidates').add(candidate.toMap());
    };

    try {
      RTCSessionDescription offer = await _peerConnection!.createOffer();
      await _peerConnection!.setLocalDescription(offer);

      await roomRef.set({'offer': offer.toMap()});

    } catch (e) {
      //
    }

    roomRef.snapshots().listen((snapshot) async {
      if (!snapshot.exists) {
        return;
      }

      final data = snapshot.data()! as Map<String, dynamic>;

      if (!data.containsKey('answer')) {
        return;
      }

      if (_peerConnection!.getRemoteDescription() != null) {
        return;
      }

      try {
        final answerData = data['answer'] as Map<String, dynamic>;

        final answer = RTCSessionDescription(
          answerData['sdp'],
          answerData['type'],
        );

        await _peerConnection!.setRemoteDescription(answer);

      } catch (e) {
        //
      }
    });

    roomRef.collection('calleeCandidates').snapshots().listen((snapshot) {
      for (var change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added) {
          try {
            final data = change.doc.data();
            if (data != null) {
              _peerConnection!.addCandidate(RTCIceCandidate(
                  data['candidate'], data['sdpMid'], data['sdpMLineIndex']));
            }
          } catch (e) {
            //
          }
        }
      }
    });
  }

  Future<void> _listenForOffer() async {
    DocumentReference roomRef = _firestore.collection('rooms').doc(widget.roomId);

    roomRef.snapshots().listen((snapshot) async {
      if (!snapshot.exists) {
        return;
      }
      
      final data = snapshot.data()! as Map<String, dynamic>;

      if (!data.containsKey('offer')) {
        return;
      }
      
      if (_peerConnection?.getRemoteDescription() != null) {
        return;
      }

      try {
        final offerData = data['offer'] as Map<String, dynamic>;

        final offer = RTCSessionDescription(
          offerData['sdp'],
          offerData['type'],
        );

        await _peerConnection?.setRemoteDescription(offer);

        await _createAnswer();

      } catch (e) {
        //
      }
    });

    roomRef.collection('callerCandidates').snapshots().listen((snapshot) {
      for (var change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added) {
          final data = change.doc.data();
          if (data != null) {
            _peerConnection?.addCandidate(RTCIceCandidate(
                data['candidate'], data['sdpMid'], data['sdpMLineIndex']));
          }
        }
      }
    });
  }
  
  Future<void> _createAnswer() async {
    DocumentReference roomRef = _firestore.collection('rooms').doc(widget.roomId);
    _peerConnection?.onIceCandidate = (RTCIceCandidate candidate) {
      roomRef.collection('calleeCandidates').add(candidate.toMap());
    };
    RTCSessionDescription answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
    await roomRef.update({'answer': answer.toMap()});
  }

  Future<void> _toggleScreenShare() async {
    if (!_isScreenSharing) {
      try {
        final screenStream = await navigator.mediaDevices.getDisplayMedia({
          'video': true,
        });

        final screenTrack = screenStream.getVideoTracks().first;
        final senders = await _peerConnection?.getSenders();
        final videoSender = senders?.firstWhere((sender) => sender.track?.kind == 'video');
        
        if (videoSender != null) {
          await videoSender.replaceTrack(screenTrack);
          _localRenderer.srcObject = screenStream;
          setState(() {
            _isScreenSharing = true;
            _isCameraOn = false;
          });
        }
      } catch (e) {
        //
      }
    } else {
      try {
        final cameraStream = await navigator.mediaDevices.getUserMedia({
          'video': true,
          'audio': false,
        });

        final cameraTrack = cameraStream.getVideoTracks().first;
        final senders = await _peerConnection?.getSenders();
        final videoSender = senders?.firstWhere((sender) => sender.track?.kind == 'video');

        if (videoSender != null) {
          await videoSender.replaceTrack(cameraTrack);
          _localRenderer.srcObject = _localStream;
          setState(() {
            _isScreenSharing = false;
            _isCameraOn = true;
          });
        }
      } catch (e) {
        //
      }
    }
  }
  
  void _toggleCamera() {
    if (_isScreenSharing) return;
    if (_localStream != null) {
      final videoTrack = _localStream!.getVideoTracks().first;
      setState(() {
        videoTrack.enabled = !videoTrack.enabled;
        _isCameraOn = videoTrack.enabled;
      });
    }
  }

  void _toggleMic() {
     if (_localStream != null) {
      final audioTrack = _localStream!.getAudioTracks().first;
      setState(() {
        audioTrack.enabled = !audioTrack.enabled;
        _isMicOn = audioTrack.enabled;
      });
    }
  }

  Future<void> _hangUp() async {
    try {
      await _localStream?.dispose();
      await _remoteStream?.dispose();
      await _peerConnection?.close();
      await _localRenderer.dispose();
      await _remoteRenderer.dispose();
      
      DocumentReference roomRef = _firestore.collection('rooms').doc(widget.roomId);
      var callerCandidates = await roomRef.collection('callerCandidates').get();
      for(var doc in callerCandidates.docs) { await doc.reference.delete(); }
      var calleeCandidates = await roomRef.collection('calleeCandidates').get();
      for(var doc in calleeCandidates.docs) { await doc.reference.delete(); }
      await roomRef.delete();

    } catch (e) {
      //
    } finally {
      if(mounted) Navigator.pop(context);
    }
  }


  @override
  void dispose() {
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    _localStream?.dispose();
    _peerConnection?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: RTCVideoView(_remoteRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
            ),
            Positioned(
              right: 20,
              top: 20,
              child: SizedBox(
                width: 120,
                height: 160,
                child: RTCVideoView(_localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
              ),
            ),
            Positioned(
              top: 20,
              left: 20,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  children: [
                    Text('Room: ${widget.roomId}', style: const TextStyle(color: Colors.white, fontSize: 16)),
                    IconButton(icon: const Icon(Icons.share, color: Colors.white), onPressed: () => Share.share('Join my call: ${widget.roomId}')),
                    IconButton(icon: const Icon(Icons.copy, color: Colors.white), onPressed: () {
                       FlutterClipboard.copy(widget.roomId).then((_){
                        if (!mounted) return;
                         FlutterToastr.show("Room code copied!", context);
                       });
                    }),
                  ],
                ),
              ),
            ),
            if(!_isConnected)
            Positioned(
              bottom: 120, left: 0, right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                  child: const Text('Waiting for other user to join...', style: TextStyle(color: Colors.white))
                ),
              )
            ),
            Positioned(
              bottom: 30, left: 0, right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                   FloatingActionButton(
                    heroTag: "mic",
                    backgroundColor: _isMicOn ? Colors.blueAccent : Colors.grey,
                    onPressed: _toggleMic,
                    child: Icon(_isMicOn ? Icons.mic : Icons.mic_off),
                  ),
                   FloatingActionButton(
                    heroTag: "screenshare",
                    backgroundColor: _isScreenSharing ? Colors.green : Colors.blueAccent,
                    onPressed: _toggleScreenShare,
                    child: Icon(_isScreenSharing ? Icons.stop_screen_share : Icons.screen_share),
                  ),
                  FloatingActionButton(
                    heroTag: "hangup",
                    backgroundColor: Colors.red,
                    onPressed: _hangUp,
                    child: const Icon(Icons.call_end),
                  ),
                   FloatingActionButton(
                    heroTag: "camera",
                    backgroundColor: _isCameraOn ? Colors.blueAccent : Colors.grey,
                    onPressed: _toggleCamera,
                    tooltip: _isScreenSharing ? "Camera disabled during screen share" : "Toggle Camera",
                    child: Icon(_isCameraOn ? Icons.videocam : Icons.videocam_off),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
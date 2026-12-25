/// The library built from `rust/zentro_engine` by `hook/build.dart`.
library;

import 'dart:ffi';

/// Answers [zentroAsk]; the bytes go back to [zentroFree].
typedef EngineReply = Void Function(Int64 number, Pointer<Uint8> answer, Size length);

@Native<Void Function(Int64, Pointer<Uint8>, Size, Pointer<NativeFunction<EngineReply>>)>(symbol: 'zentro_ask')
external void zentroAsk(int number, Pointer<Uint8> question, int length, Pointer<NativeFunction<EngineReply>> to);

@Native<Void Function(Int64)>(symbol: 'zentro_cancel')
external void zentroCancel(int number);

@Native<Void Function(Pointer<Uint8>, Size)>(symbol: 'zentro_free')
external void zentroFree(Pointer<Uint8> answer, int length);

/// libmpv's `mpv_stream_cb_open_ro_fn`.
typedef StreamOpen = Int Function(Pointer<Void> data, Pointer<Char> address, Pointer<Void> info);

@Native<StreamOpen>(symbol: 'zentro_open')
external int zentroOpen(Pointer<Void> data, Pointer<Char> address, Pointer<Void> info);

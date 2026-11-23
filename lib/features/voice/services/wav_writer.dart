import 'dart:io';
import 'dart:typed_data';

/// Builds a standard 16-bit PCM WAV from raw little-endian PCM samples.
class WavWriter {
  WavWriter._();

  static Future<File> wrapPcm16File({
    required File pcmFile,
    required String wavPath,
    required int sampleRate,
    required int numChannels,
  }) async {
    final pcmBytes = await pcmFile.readAsBytes();
    final wavBytes = wrapPcm16Bytes(
      pcmBytes,
      sampleRate: sampleRate,
      numChannels: numChannels,
    );
    final out = File(wavPath);
    await out.writeAsBytes(wavBytes, flush: true);
    return out;
  }

  static Uint8List wrapPcm16Bytes(
    List<int> pcmBytes, {
    required int sampleRate,
    required int numChannels,
  }) {
    const bitsPerSample = 16;
    final byteRate = sampleRate * numChannels * bitsPerSample ~/ 8;
    final blockAlign = numChannels * bitsPerSample ~/ 8;
    final dataSize = pcmBytes.length;
    final fileSizeMinus8 = 36 + dataSize;

    final header = ByteData(44);
    void writeAscii(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        header.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    header.setUint32(4, fileSizeMinus8, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    header.setUint32(16, 16, Endian.little); // PCM fmt chunk
    header.setUint16(20, 1, Endian.little); // PCM
    header.setUint16(22, numChannels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    writeAscii(36, 'data');
    header.setUint32(40, dataSize, Endian.little);

    final out = Uint8List(44 + dataSize);
    out.setAll(0, header.buffer.asUint8List());
    out.setAll(44, pcmBytes);
    return out;
  }
}

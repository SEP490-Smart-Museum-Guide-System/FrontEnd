import 'package:image_picker/image_picker.dart';
import 'image_picker_stub.dart';

Future<PickedImageData?> pickImageFromDevice({bool useCamera = false}) async {
  final file = await ImagePicker().pickImage(
    source: useCamera ? ImageSource.camera : ImageSource.gallery,
    preferredCameraDevice: CameraDevice.rear,
  );
  if (file == null) return null;
  return PickedImageData(bytes: await file.readAsBytes(), filename: file.name);
}

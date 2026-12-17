# /// script
# dependencies = ["protovalidate==2.2.0", "protobuf>=6"]
# ///
"""Run with uv run tools/test-texture-source.py from the repository root."""

import subprocess
import unittest

import protovalidate
from google.protobuf import descriptor_pb2, descriptor_pool, message_factory


def load_texture():
    # Use the actual schema and validation rules, without generated bindings.
    image = subprocess.check_output(["buf", "build", "--as-file-descriptor-set", "-o", "-"])
    pool = descriptor_pool.Default()
    for file in descriptor_pb2.FileDescriptorSet.FromString(image).file:
        try:
            pool.FindFileByName(file.name)
        except KeyError:
            pool.Add(file)
    descriptor = pool.FindMessageTypeByName("motif.data.core.v1.GeneratedTextureRepresentation")
    return message_factory.GetMessageClass(descriptor)


Texture = load_texture()


class TextureSourceTest(unittest.TestCase):
    def setUp(self):
        self.texture = Texture()
        self.texture.id.representation_id = bytes([1]) * 16
        self.texture.original.representation_id = bytes([2]) * 16
        source = self.texture.source
        source.model.model_id = bytes([3]) * 16
        source.model.model_version = 42
        self.ref = source.data.add(component_id=4, entity_id=bytes([4]) * 16)
        self.ref.model.CopyFrom(source.model)

    def test_qualified_source_with_additional_dependencies(self):
        self.texture.source.data.add(component_id=5).this_entity.SetInParent()
        protovalidate.validate(self.texture)

    def test_relative_source(self):
        self.ref.this_entity.SetInParent()
        self.ref.ClearField("model")
        self.texture.source.ClearField("model")
        protovalidate.validate(self.texture)

    def test_unqualified_entity(self):
        self.ref.ClearField("model")
        with self.assertRaises(protovalidate.ValidationError):
            protovalidate.validate(self.texture)

    def test_different_version(self):
        self.ref.model.model_version += 1
        with self.assertRaises(protovalidate.ValidationError):
            protovalidate.validate(self.texture)

    def test_wrong_component(self):
        self.ref.component_id = 5
        with self.assertRaises(protovalidate.ValidationError):
            protovalidate.validate(self.texture)


if __name__ == "__main__":
    unittest.main()

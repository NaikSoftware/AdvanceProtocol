class_name MapBake
extends Resource
## Запечений при експорті результат побудови дошки (BuildCache у режимі збірки). Ресурс, а не .bin:
## типовий фільтр експорту «усі ресурси» пакує його без правки пресету.

## Розмір var_to_bytes до стиснення: перевірка, що розпаковано повністю.
@export var raw_size: int = 0
## zstd від var_to_bytes значення — ті самі байти, що й у .bin кешу user://.
@export var data: PackedByteArray = PackedByteArray()

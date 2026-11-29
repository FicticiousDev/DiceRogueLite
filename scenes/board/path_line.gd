class_name PathLine
extends MeshInstance3D

## Solid flat line along a path of board positions, ending in an arrowhead, e.g. an enemy's forecast move. Positions are
## in the parent's (board's) space.

const WIDTH: float = 0.09
const HEAD_LENGTH: float = 0.32
const HEAD_WIDTH: float = 0.3
## The tip stops this far short of the last point (the piece standing there)
const TIP_GAP: float = 0.1


## Line through [points] (at least two) in [color].
func setup(points: Array[Vector3], color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# The head takes the end of the last segment
	var line: Array[Vector3] = points.duplicate()
	var end: Vector3 = line.back()
	var direction := _flat(end - line[line.size() - 2])
	var tip := end - direction * TIP_GAP
	var base := tip - direction * HEAD_LENGTH
	line[line.size() - 1] = base

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides: Array[Vector3] = []
	for i in line.size():
		var tangent := _flat(line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)])
		sides.append(Vector3(-tangent.z, 0.0, tangent.x) * WIDTH / 2.0)
	for i in line.size() - 1:
		_quad(surface, line[i] - sides[i], line[i] + sides[i], line[i + 1] + sides[i + 1], line[i + 1] - sides[i + 1])
	var across := Vector3(-direction.z, 0.0, direction.x) * HEAD_WIDTH / 2.0
	surface.add_vertex(base - across)
	surface.add_vertex(base + across)
	surface.add_vertex(Vector3(tip.x, base.y, tip.z))
	surface.set_material(material)
	mesh = surface.commit()


func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for point in [a, b, c, a, c, d]:
		surface.add_vertex(point)


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z).normalized()

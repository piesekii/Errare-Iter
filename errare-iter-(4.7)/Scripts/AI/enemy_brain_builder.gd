@tool
class_name EnemyBrainBuilder
extends RefCounted
## Monta os cérebros (BehaviorTree .tres) de exemplo a partir das tasks Enemy*.
## Rode pelo menu: Scripts/Tools/build_enemy_brains.gd -> File > Run (Ctrl+Shift+X) no editor de script.
## Os cérebros também podem ser editados à mão no painel LimboAI; este script só gera o ponto de partida.
##
## Peças reutilizáveis (sub-árvores): patrulha, investigar, procurar, combate agressivo, combate covarde.
## Cérebros: cada um só escolhe QUAL sub-árvore usar em cada situação.


static func build_all(dir: String = "res://Enemies/Brains") -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var patrol := _save(_tree("Patrulha: escolhe um ponto, anda até ele e descansa.",
			_seq("Patrulhar", [EnemyPickPatrolPoint.new(), _move(Enemy.Point.PATROL, Enemy.Speed.WALK, 0.6), EnemyIdle.new()])),
			dir + "/sub_patrol.tres")
	var investigate := _save(_tree("Investigar: foi ver de onde veio o barulho/vulto.",
			_seq("Investigar", [_move(Enemy.Point.SUSPECT, Enemy.Speed.CAUTIOUS, 1.0), _look(2.5)])),
			dir + "/sub_investigate.tres")
	var search := _save(_tree("Procurar: perdeu o alvo de vista; vai até onde o viu por último.",
			_seq("Procurar", [_move(Enemy.Point.LAST_KNOWN, Enemy.Speed.RUN, 1.0), _look(3.0)])),
			dir + "/sub_search.tres")
	var combat_aggressive := _save(_tree("Combate agressivo: ataca quando pode; senão corre atrás do alvo e o encara.",
			_dyn("Combate agressivo", [
				_seq("Atacar", [EnemyCheckAttack.new(), _face(20.0), EnemyAttack.new()]),
				_seq("Perseguir", [_move(Enemy.Point.PLAYER, Enemy.Speed.RUN, -1.0), _face(5.0)]),
			])), dir + "/sub_combat_aggressive.tres")
	var combat_coward := _save(_tree("Combate covarde: foge ferido, só luta encurralado, senão mantém distância.",
			_dyn("Combate covarde", [
				_seq("Ferido: foge", [EnemyCheckHealth.new(), _flee(), EnemyIdle.new()]),
				_seq("Encurralado: reage", [_dist(0.0, 2.0), EnemyCheckAttack.new(), _face(20.0), EnemyAttack.new()]),
				EnemyKeepDistance.new(),
				_face(5.0),
			])), dir + "/sub_combat_coward.tres")

	_save(_tree("Agressivo: persegue e ataca assim que percebe o jogador.", _root([
			_seq("Atordoado", [EnemyCheckStaggered.new(), _idle(0.05)]),
			_seq("Detectou", [_aware(Enemy.Awareness.DETECTED), _sub(combat_aggressive)]),
			_seq("Perdeu de vista", [_aware(Enemy.Awareness.SEARCHING), _sub(search)]),
			_seq("Desconfiado", [_aware(Enemy.Awareness.SUSPICIOUS), _sub(investigate)]),
			_sub(patrol),
		])), dir + "/brain_aggressive.tres")
	_save(_tree("Covarde: patrulha, foge quando ferido e mantém distância do jogador.", _root([
			_seq("Atordoado", [EnemyCheckStaggered.new(), _idle(0.05)]),
			_seq("Detectou", [_aware(Enemy.Awareness.DETECTED), _sub(combat_coward)]),
			_seq("Perdeu de vista", [_aware(Enemy.Awareness.SEARCHING), _sub(search)]),
			_seq("Desconfiado", [_aware(Enemy.Awareness.SUSPICIOUS), _sub(investigate)]),
			_sub(patrol),
		])), dir + "/brain_coward.tres")


# ---------------------------------------------------------------- helpers de montagem

static func _tree(description: String, root: BTTask) -> BehaviorTree:
	var bt := BehaviorTree.new()
	bt.description = description
	bt.root_task = root
	return bt


static func _save(bt: BehaviorTree, path: String) -> BehaviorTree:
	var err := ResourceSaver.save(bt, path)
	if err != OK:
		push_error("EnemyBrainBuilder: falhou ao salvar %s (erro %d)" % [path, err])
		return bt
	bt.take_over_path(path)
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as BehaviorTree


static func _with(parent: BTTask, name: String, children: Array) -> BTTask:
	parent.custom_name = name
	for c in children:
		parent.add_child(c)
	return parent


static func _seq(name: String, children: Array) -> BTTask:
	return _with(BTSequence.new(), name, children)


static func _dyn(name: String, children: Array) -> BTTask:
	return _with(BTDynamicSelector.new(), name, children)


static func _root(children: Array) -> BTTask:
	return _with(BTDynamicSelector.new(), "Cérebro", children)


static func _sub(bt: BehaviorTree) -> BTSubtree:
	var s := BTSubtree.new()
	s.subtree = bt
	return s


static func _move(point: Enemy.Point, speed: Enemy.Speed, stop: float) -> EnemyMoveTo:
	var t := EnemyMoveTo.new()
	t.point = point
	t.speed = speed
	t.stop_distance = stop
	return t


static func _face(tolerance: float) -> EnemyFaceTarget:
	var t := EnemyFaceTarget.new()
	t.tolerance_deg = tolerance
	return t


static func _flee() -> EnemyFlee:
	return EnemyFlee.new()


static func _look(seconds: float) -> EnemyLookAround:
	var t := EnemyLookAround.new()
	t.duration = seconds
	return t


static func _idle(seconds: float) -> EnemyIdle:
	var t := EnemyIdle.new()
	t.min_time = seconds
	t.max_time = seconds
	return t


static func _aware(state: Enemy.Awareness) -> EnemyCheckAwareness:
	var t := EnemyCheckAwareness.new()
	t.state = state
	return t


static func _dist(lo: float, hi: float) -> EnemyCheckDistance:
	var t := EnemyCheckDistance.new()
	t.min_distance = lo
	t.max_distance = hi
	return t

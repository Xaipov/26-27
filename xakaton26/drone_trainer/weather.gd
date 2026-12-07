class_name Weather
extends RefCounted
## Параметры погоды для эмулятора. Направление ветра указывается как «откуда дует»
## (градусы от севера по часовой). Север в сцене — это -Z, восток — +X.

var wind_speed := 3.0      # м/с, средний ветер
var wind_dir := 270.0      # ° откуда дует
var gust := 2.0            # м/с, максимальная добавка порывов
var temperature := 15.0    # °C
var fog := 0.0             # 0..1
var rain := 0.0            # 0..1
var clouds := 0.2          # 0..1
var hour := 12.0           # время суток, 5..19


static func random() -> Weather:
	var w := Weather.new()
	w.wind_speed = snappedf(pow(randf(), 1.5) * 13.0, 0.5)
	w.wind_dir = float(randi_range(0, 71) * 5)
	w.gust = snappedf(w.wind_speed * randf_range(0.1, 0.6), 0.5)
	w.temperature = snappedf(randf_range(-10.0, 33.0), 1.0)
	w.hour = snappedf(randf_range(7.0, 19.0), 0.5)
	w.clouds = snappedf(randf(), 0.05)
	w.fog = snappedf(randf_range(0.2, 0.8), 0.05) if randf() < 0.25 else 0.0
	w.rain = snappedf(randf_range(0.2, 1.0), 0.05) if (w.clouds > 0.6 and randf() < 0.5) else 0.0
	return w


## Вектор ветра (куда дует, м/с) в момент времени t с порывами.
func wind_vector(t: float) -> Vector3:
	var a := deg_to_rad(wind_dir)
	var toward := Vector3(-sin(a), 0.0, cos(a))
	var g := maxf(0.0, sin(t * 0.7) * sin(t * 1.9 + 0.5))
	var turb := 0.04 * wind_speed * sin(t * 3.1)
	return toward * maxf(0.0, wind_speed + gust * g + turb)


func compass_name() -> String:
	var names := ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
	return names[int(round(wind_dir / 45.0)) % 8]


func visibility_m() -> float:
	return lerpf(8000.0, 150.0, clampf(fog, 0.0, 1.0))


## Множитель расхода батареи: холод и ветер увеличивают расход.
func drain_factor(current_wind: float) -> float:
	var f := 1.0 + current_wind / 25.0
	if temperature < -5.0:
		f *= 1.6
	elif temperature < 5.0:
		f *= 1.3
	return f


func describe(current_wind: float) -> String:
	var hh := int(hour)
	var mm := int((hour - hh) * 60.0)
	var sky := "ясно" if clouds < 0.25 else ("переменная облачность" if clouds < 0.6 else "пасмурно")
	var vis := visibility_m()
	var vis_txt := ("%.1f км" % (vis / 1000.0)) if vis >= 1000.0 else ("%d м" % int(vis))
	var precip := "нет"
	if rain >= 0.01:
		var kind := "снег" if temperature <= 0.0 else "дождь"
		var power := "лёгкий " if rain < 0.4 else ("" if rain < 0.75 else "сильный ")
		precip = power + kind
	return "Погода\nВетер: %.1f м/с, дует с: %s (порывы до +%.0f)\nТемпература: %+d °C\nНебо: %s, %02d:%02d\nВидимость: %s\nОсадки: %s" % [
		current_wind, compass_name(), gust, int(temperature), sky, hh, mm, vis_txt, precip]


func warnings(current_wind: float) -> Array:
	var out: Array = []
	if current_wind >= 10.0:
		out.append("Сильный ветер: дрон сносит, расход батареи выше")
	if rain >= 0.01:
		out.append("Осадки: опасны для электроники дрона")
	if visibility_m() < 500.0:
		out.append("Плохая видимость: держите дрон в прямой видимости")
	if temperature < 5.0:
		out.append("Холод: батарея разряжается быстрее")
	elif temperature > 35.0:
		out.append("Жара: следите за перегревом")
	return out

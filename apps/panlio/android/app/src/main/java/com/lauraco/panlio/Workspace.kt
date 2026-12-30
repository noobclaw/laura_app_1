package com.lauraco.panlio

import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.jsonObject
import java.time.LocalDate
import java.time.YearMonth

@Serializable data class Meal(val recipe:String, val scale:Int=1, val denominator:Int?=null) {
    val portions get() = Rational(scale.toLong(), denominator?.toLong() ?: 1L) * Rational(1)
    companion object { val halves = listOf(1,2,3,4,6,8) }
}

@Serializable data class CustomGroceryItem(
    val week: Int, val name: String, val qty: String = "1", val unit: String = "each",
    val aisle: String = "other", val price: String = "", val id: String = java.util.UUID.randomUUID().toString()
) {
    val valid get() = name.isNotBlank() && (Rational.parse(qty) ?: Rational.zero) > Rational.zero &&
        aisle in Data.catalog.aisles && unit in Data.catalog.unitAliases.values
    fun row(): GroceryRow {
        val line = IngredientParser.parse("$qty $unit item")
        return GroceryRow(name,line.dimension,line.amount,listOf(line),false,this)
    }
}
@Serializable data class Workspace(
    val revision:Long=0,val stamp:Long=0,val recipes:List<Recipe> = emptyList(),
    val meals:Map<String,Meal> = emptyMap(),val template:Map<String,Meal> = emptyMap(),
    val lots:Map<String,Lot> = emptyMap(),val checked:Set<String> = emptySet(),val estimates:Set<String> = emptySet(),
    val gear:Set<String> = appliances.toSet(),val exclude:String="",val cap:String="",val language:String="en",
    val strict:Boolean=false,val metric:Boolean=false,val deduct:Boolean=false,
    val customItems:List<CustomGroceryItem> = emptyList()
) {
    val all get() = recipes + Data.starters
    val exclusions get() = exclude.lowercase().split(',').map { Data.canonical(it,language) }.filter { it.isNotEmpty() }.toSet()
    val suggestions get():List<Recipe> {
        val hidden=exclusions
        return all.filter { RecipeFilterEngine.allows(it,gear,hidden,strict) }
    }
    fun weekMeals(week:Int) = meals.filterKeys { it.startsWith(week.toString()+"/") }
    fun weekOffsets():List<Int> {
        val saved=meals.keys.mapNotNull { it.substringBefore('/').toIntOrNull() }
        return ((0..12).toList()+saved.map { (it-monday)/7 }).distinct()
    }
    fun demo(week:Int) = copy(meals=meals+Data.starters.take(3).mapIndexed { i,r -> "$week/$i/2" to Meal(r.id) })
    fun saveTemplate(week:Int) = copy(template=weekMeals(week).mapKeys { it.key.substringAfter('/') })
    fun reuse(week:Int) = copy(meals=meals+template.mapKeys { "$week/"+it.key })
    fun rows(week:Int) = GroceryMergeEngine.rebuild(weekMeals(week).toSortedMap().values.flatMap { meal ->
        val r=all.firstOrNull { it.id==meal.recipe }
        r?.ingredients?.map { IngredientParser.parse(it,metric,meal.scale,r.title,meal.denominator ?: 1) }.orEmpty()
    },estimates) + customItems.filter { it.week == week }.map { it.row() }

    fun deleteRecipe(id: String) = copy(
        recipes = recipes.filterNot { it.id == id },
        meals = meals.filterValues { it.recipe != id },
        template = template.filterValues { it.recipe != id }
    )
    fun available(week:Int,first:Int=monday):Workspace {
        if(week<=first || lots.values.none { it.confirmed }) return this
        val projected=lots.toMutableMap()
        val weeks=meals.keys.mapNotNull { it.substringBefore('/').toIntOrNull() }.toSortedSet()
        for(day in weeks) {
            if(day !in first until week) continue
            for(row in rows(day)) {
                val need=row.amount ?: continue
                val lot=projected[row.id]?.takeIf { it.confirmed } ?: continue
                val qty=PantryBudgetEngine.quantity(lot.qty,row.dimension,metric) ?: continue
                projected[row.id]=lot.copy(qty=maxOf(Rational.zero,qty-need).toString())
            }
        }
        return copy(lots=projected)
    }
    fun purchase(row:GroceryRow,pro:Boolean):Pack {
        val original=lots[row.id] ?: Lot(price=row.custom?.price.orEmpty())
        val lot=PantryBudgetEngine.normalized(original,row.dimension,metric)
        return PantryBudgetEngine.purchase(row.amount,lot,pro && deduct,original.size.isNotBlank())
    }
    fun coverage(row:GroceryRow):Double {
        val lot=lots[row.id] ?: return 0.0
        val need=row.amount ?: return 0.0
        if(!lot.confirmed || need<=Rational.zero) return 0.0
        val qty=PantryBudgetEngine.quantity(lot.qty,row.dimension,metric) ?: return 0.0
        return minOf(1.0,(qty/need).value)
    }
    fun covered(row:GroceryRow)=coverage(row)>0
    fun snapshot()=Data.json.encodeToString(this).encodeToByteArray()
    fun conflict(other:Workspace)=other.revision<=revision && this!=other
    fun changes(other:Workspace):List<String> {
        fun delta(a:Set<String>,b:Set<String>)=(a-b).sorted().map { "− "+it }+(b-a).sorted().map { "+ "+it }
        fun planned(w:Workspace):Set<String> {
            val titles=w.all.associate { it.id to it.title }
            return w.meals.map { (key,meal) -> key+" · "+titles[meal.recipe]+" ×"+meal.portions }.toSet()
        }
        val result=mutableListOf<String>()
        result+=(recipes-other.recipes.toSet()).map { "− "+it.title }
        result+=(other.recipes-recipes.toSet()).map { "+ "+it.title }
        fun items(w: Workspace) = w.customItems.map { it.name+" "+it.qty+" "+it.unit }.toSet()
        result += delta(items(this),items(other))
        result+=delta(planned(this),planned(other))
        (lots.keys+other.lots.keys).sorted().forEach { key ->
            val a=lots[key]
            val b=other.lots[key]
            if(a!=b) {
                result+=key+" · "+(a?.qty ?: "–")+" → "+(b?.qty ?: "–")
                result+=(a?.size ?: "–")+" @ "+(a?.price ?: "–")+" → "+(b?.size ?: "–")+" @ "+(b?.price ?: "–")
            }
        }
        result+=delta(checked,other.checked).map { it.take(80) }
        return result
    }
    fun merge(other:Workspace)=copy(revision=maxOf(revision,other.revision),recipes=(recipes+other.recipes).distinctBy { it.id },
        customItems=(customItems+other.customItems).distinctBy { it.id },
        meals=other.meals+meals,lots=other.lots+lots,template=other.template+template,checked=checked+other.checked)
    companion object {
        val monday get()=LocalDate.now().with(java.time.DayOfWeek.MONDAY).toEpochDay().toInt()
        fun decode(bytes:ByteArray):Workspace {
            val text=bytes.decodeToString()
            val keys=Data.json.parseToJsonElement(text).jsonObject.keys
            require(keys.containsAll(listOf("revision","stamp","recipes","meals","template","checked","lots","gear","language","deduct","metric","cap","estimates","exclude","strict")))
            val w=Data.json.decodeFromString<Workspace>(text)
            require(w.meals.keys.all { it.matches(Regex("""-?\d{1,7}/[0-6]/[0-2]""")) })
            require(w.template.keys.all { it.matches(Regex("""[0-6]/[0-2]""")) })
            val ids=w.all.map { it.id }.toSet()
            require(w.revision in 0..Long.MAX_VALUE-1000000 && ids.size==w.all.size && w.recipes.all { it.valid } && appliances.containsAll(w.gear))
            require((w.meals.values+w.template.values).all { it.recipe in ids && it.scale in listOf(1,2,3,4,6) && (it.denominator ?: 1) in 1..2 })
            require(w.customItems.all { it.valid } && w.customItems.distinctBy { it.id }.size == w.customItems.size)
            return w
        }
    }
}
enum class Action { web,scan,bulk,next,save_week,reuse_week,stores,zones,deduct,merge,manual,paste }
@Serializable data class Quota(val month:String="",val web:Int=0,val scan:Int=0,val bulk:Int=0) {
    fun permits(action:Action,pro:Boolean,existing:Boolean=false)=pro || when(action) {
        Action.manual,Action.paste -> true
        Action.web -> month!=YearMonth.now().toString() || web<5
        Action.scan -> month!=YearMonth.now().toString() || scan<3
        Action.bulk -> bulk<10
        Action.next -> existing
        else -> false
    }
    fun committed(action:Action,count:Int,pro:Boolean):Quota {
        if(count<=0 || pro) return this
        val now=YearMonth.now().toString()
        val q=if(month==now) this else copy(month=now,web=0,scan=0)
        return when(action) {
            Action.web -> q.copy(web=q.web+count)
            Action.scan -> q.copy(scan=q.scan+count)
            Action.bulk -> q.copy(bulk=bulk+count)
            else -> q
        }
    }
}

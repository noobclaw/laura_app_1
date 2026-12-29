package com.lauraco.panlio

import android.content.Context
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable data class Grocery(val name:String, val aisle:String, val aliases:List<String>, val allergenTags:List<String>, val densityGramsPerUsCup:Int?=null)
@Serializable data class Catalog(val ingredients:List<Grocery>,val unitAliases:Map<String,String>,val factors:Map<String,String>,val fractions:Map<String,String>,val aisles:List<String>)
object Data {
    val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    lateinit var catalog: Catalog
    lateinit var starters: List<Recipe>
    lateinit var index: Map<String,Grocery>
    fun load(context: Context) {
        load { name -> context.assets.open(name).bufferedReader().use { it.readText() } }
    }
    fun load(read: (String)->String) {
        catalog = json.decodeFromString<Catalog>(read("ingredient_catalog.json"))
        starters = json.decodeFromString<List<Recipe>>(read("starter_recipes.json"))
        index = buildMap { for (x in catalog.ingredients) for (key in x.aliases+x.name) put(key,x) }
    }
}
data class Ingredient(val name:String,val unit:String,val dimension:String,val raw:String,val source:String,val low:Rational?,val high:Rational?,val factor:Rational,val scaled:Boolean=false) {
    val item get() = Data.index[name]
    val amount get() = if(high==null) low?.times(factor) else null
    val label get() = if(low==null) raw else low.toString()+(high?.let { "–"+it } ?: "")+(if(unit=="each") "" else " "+unit)
}
object IngredientParser {
    private val quantity = Regex("""^((?:\d+\s+)?\d+/\d+|\d*\.?\d+)(?:\s*[-–]\s*(\d*\.?\d+))?\s*""")
    private val prep = "of medium large small finely chopped diced minced melted grated sliced hot washed scalded boiling salted cold thin fresh".split(" ")
    fun parse(raw:String, metric:Boolean=false, scale:Int=1, source:String=""): Ingredient {
        val s = Rational.expand(raw.lowercase())
        val m = quantity.find(s)
        fun number(i:Int) = m?.groupValues?.get(i)?.let { Rational.parse(it)?.times(Rational(scale.toLong())) }
        val low = number(1)
        var words = s.drop(m?.value?.length ?: 0).substringBefore(',').replace(".","").split(" ").filter { it.isNotEmpty() }
        var unit = "each"
        if(low!=null) for (k in 2 downTo 1) {
            if(words.size<=k) continue
            unit = Data.catalog.unitAliases[words.take(k).joinToString(" ")] ?: continue
            words = words.drop(k)
            break
        }
        while(words.size>1 && words.first() in prep && words.joinToString(" ") !in Data.index) words=words.drop(1)
        val key = words.joinToString(" ").removeSuffix(" to taste").replace("cooked oatmeal","oatmeal")
        val parts = (Data.catalog.factors[unit] ?: unit+" 1").split(" ")
        val factor = if(metric && unit=="cup") Rational(250) else requireNotNull(Rational.parse(parts[1]))
        return Ingredient(Data.index[key]?.name ?: key,unit,parts[0],raw,source,low,number(2),factor,scale!=1)
    }
}

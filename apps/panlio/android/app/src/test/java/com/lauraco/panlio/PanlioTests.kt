package com.lauraco.panlio

import android.graphics.BitmapFactory
import com.android.billingclient.api.Purchase
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.RuntimeEnvironment
import java.util.Base64

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class PanlioTests {
    private fun read(name:String)=requireNotNull(javaClass.getResourceAsStream("/"+name)).bufferedReader().use { it.readText() }
    private val v=Json.parseToJsonElement(read("merge_test_vectors.json")).jsonObject
    private fun str(k:String)=v.getValue(k).jsonPrimitive.content
    private fun strings(k:String)=v.getValue(k).jsonArray.map { it.jsonPrimitive.content }
    private fun ints(k:String)=strings(k).map { it.toInt() }
    private fun matrix(k:String)=v.getValue(k).jsonArray.map { a -> a.jsonArray.map { it.jsonPrimitive.content } }
    private fun pair(a:List<String>,metric:Boolean=false)=a.take(2).mapIndexed { i,s -> IngredientParser.parse(s,metric,source=i.toString()) }
    @Before fun setup() { Data.load(::read) }

    @Test fun testTC01Scaling() {
        for(a in matrix("fractions")) assertEquals(a[1],IngredientParser.parse(a[0],scale=2).label.substringBefore(' '))
        assertEquals(Rational(1),Rational.parse("1/3")!!*Rational(3))
        assertNull(Rational.parse("1/0"))
    }
    @Test fun testTC02Merge() {
        for(a in matrix("exact")) for(i in 0..1) {
            val row=GroceryMergeEngine.rebuild(pair(a,i==1)).single()
            assertEquals(a[2+i],row.amount?.display)
            assertEquals(listOf("0","1"),row.lines.map { it.source })
        }
    }
    @Test fun testTC03Separate() {
        for(a in matrix("separate")) {
            val rows=GroceryMergeEngine.rebuild(pair(a))
            assertEquals(1,rows.map { it.name }.distinct().size)
            if(a.first()=="salt") { assertNull(rows.single().amount); assertTrue(rows.single().label.contains("to taste")) }
            else assertEquals(2,rows.size)
            assertEquals(a.toSet(),rows.flatMap { it.lines }.map { it.raw }.toSet())
        }
    }
    @Test fun testTC04Undo() {
        val lines=pair(matrix("separate")[0])
        val row=GroceryMergeEngine.rebuild(lines,setOf("flour")).single()
        val a=ints("estimate")
        assertEquals(a[0],Data.index["flour"]!!.densityGramsPerUsCup!!)
        assertTrue(row.estimated)
        assertEquals(Rational(a[1].toLong()),row.amount)
        assertEquals(2,row.lines.size)
        assertEquals(a[2],GroceryMergeEngine.rebuild(lines).size)
    }
    @Test fun testTC05Swap() {
        val start=Workspace().demo(0)
        val before=start.rows(0)
        val key="0/"+before.first { it.name=="paprika" }.signature
        val w=start.copy(checked=setOf(key),meals=start.meals+("0/1/2" to Meal(Data.starters[ints("swap")[3]].id)))
        assertEquals(Rational(9),before.first { it.name=="garlic" }.amount)
        assertTrue(before.any { it.name=="chickpeas" })
        assertFalse(w.rows(0).any { it.name=="chickpeas" })
        assertEquals(Rational(7),w.rows(0).first { it.name=="garlic" }.amount)
        assertTrue(w.rows(0).any { "0/"+it.signature in w.checked })
    }
    @Test fun testTC06Web() {
        strings("html").forEach {
            val r=RecipeImporter.html(it)
            assertEquals("Pan Bread",r.title)
            assertEquals(listOf("1 cup flour","1 tsp salt"),r.ingredients)
            assertEquals(listOf("Mix.","Bake."),r.directions)
        }
        strings("errors").forEach { assertTrue(runCatching { RecipeImporter.html(it) }.isFailure) }
    }
    @Test fun testTC07Text() {
        val r=RecipeImporter.text(str("ocr"),true)
        assertEquals(4,r.servings)
        assertEquals(listOf("large pinch of salt","l/2 cup milk"),r.ingredients)
        assertEquals(listOf("Whisk.","Cook."),r.directions)
        assertTrue(r.unverified==true)
        assertFalse(RecipeImporter.text("").valid)
    }
    @Test fun testTC08Archive() {
        val b=RecipeImporter.batch(Base64.getDecoder().decode(str("archive")))
        val p=b.preview(emptyList(),10)
        assertEquals(ints("counts"),listOf(p.imported.size,p.skipped,b.failed,b.total))
        assertEquals(b.total,p.imported.size+p.skipped+b.failed)
        assertEquals(2,p.remaining)
        assertEquals(b.recipes.size,b.withCopies(emptyList(),"1").preview(emptyList(),100).imported.size)
        assertEquals(12,b.preview(emptyList(),100).imported.size)
        assertTrue("½" in p.imported.first().ingredients.first())
    }
    @Test fun testTC09Starters() {
        assertEquals(str("starterCount").toInt(),Data.starters.size)
        Data.starters.forEach { r ->
            assertTrue(r.valid && r.ingredients.size>=3 && r.directions.size>=2)
            assertTrue(appliances.containsAll(r.equipment))
            assertFalse(r.toString().contains("lorem",true))
            r.ingredients.forEach { assertNotNull(it,IngredientParser.parse(it).item) }
        }
    }
    @Test fun testLocalizedCatalogAndLegacySnapshot() {
        val data=Json.parseToJsonElement(Workspace().snapshot().decodeToString()).jsonObject
        val legacy=JsonObject(data-"customItems").toString().encodeToByteArray()
        assertTrue(Workspace.decode(legacy).customItems.isEmpty())
        for (language in languages) {
            for (recipe in Data.starters) {
                assertNotNull(recipe.titles?.get(language))
                for (raw in recipe.ingredients) {
                    val line=IngredientParser.parse(raw)
                    assertNotNull(raw,Data.catalog.displayNames[language]?.get(line.name))
                    assertNotNull(raw,Data.catalog.unitNames[language]?.get(line.unit))
                }
            }
        }
        assertTrue(Data.starters.first().titleIn("de").contains("Knoblauch"))
        assertEquals("flour",Data.stock("300 g 中筋面粉",true,"zh-Hans").name)
    }

    @Test fun testTC10Equipment() {
        val w=Workspace(gear=strings("gear").toSet())
        assertTrue(w.suggestions.isNotEmpty())
        assertTrue(w.suggestions.none { "oven" in it.equipment || "air_fryer" in it.equipment })
        assertFalse(RecipeFilterEngine.allows(Recipe(equipment=listOf("air_fryer")),w.gear,emptySet(),false))
    }
    @Test fun testTC11Allergens() {
        val exclusions=strings("excluded").toSet()
        listOf("shrimp","crab","peanut").forEach {
            assertEquals(MatchState.Excluded,RecipeFilterEngine.tag(Recipe(ingredients=listOf(it)),exclusions))
        }
        for(r in listOf(Recipe(ingredients=listOf(str("unknown"))),Recipe(ingredients=listOf("salt"),unverified=true))) {
            assertEquals(MatchState.Unknown,RecipeFilterEngine.tag(r,exclusions))
            assertFalse(RecipeFilterEngine.allows(r,emptySet(),exclusions,true))
        }
    }
    @Test fun testTC12Budget() {
        assertEquals(Rational(1000),PantryBudgetEngine.quantity("1 kg","g",false))
        assertNull(PantryBudgetEngine.quantity("1 cup","g",false))
        val flour=GroceryMergeEngine.rebuild(pair(matrix("exact")[0])).single()
        val pantry=Workspace(lots=mapOf(flour.id to Lot(qty="300 g",size="1 kg",price="3.49",confirmed=true)),deduct=true)
        assertEquals(0.4,pantry.coverage(flour),0.0001)
        assertEquals(349L,pantry.purchase(flour,true).cost!!)
        val weeks=Workspace(lots=mapOf("garlic|clove" to Lot(qty="12",confirmed=true)),deduct=true).demo(0).demo(7)
        assertEquals("3",weeks.available(7,0).lots["garlic|clove"]?.qty)
        assertEquals("12",weeks.lots["garlic|clove"]?.qty)
        val a=ints("pack").map { it.toLong() }
        val lot=Lot(qty=a[1].toString(),size=a[3].toString(),price="3.49",confirmed=true)
        val p=PantryBudgetEngine.purchase(Rational(a[0]),lot,true)
        assertEquals(Rational(a[2]),p.net)
        assertEquals(a[4],p.cost!!)
        assertEquals(a[5],p.packs)
        assertEquals(Rational(a[0]),PantryBudgetEngine.purchase(Rational(a[0]),lot.copy(confirmed=false),true).net)
        val b=ints("budget")
        val costs=List(b[0]) { b[1].toLong() }
        val cap=b[3].toLong()
        assertEquals(Budget.BudgetIncomplete(b[2]),PantryBudgetEngine.budget(costs+List(b[2]) { null },cap))
        assertEquals(Budget.WithinBudget,PantryBudgetEngine.budget(costs,cap))
        assertEquals(Budget.OverBudget,PantryBudgetEngine.budget(listOf(b[4].toLong()),cap))
    }
    @Test @GraphicsMode(GraphicsMode.Mode.NATIVE) fun testTC13Share() {
        val w=Workspace(revision=8,stamp=1700000000,lots=mapOf("olive oil|ml" to Lot(price="3.49"))).demo(0)
        val s=ShareCardRenderer.text(w,0,true)
        assertTrue("Panlio · r8" in s && "PRODUCE" in s && timestamp(w.stamp) in s)
        assertFalse(money(349) in s)
        assertTrue(money(349) in ShareCardRenderer.text(w,0,false))
        val png=ShareCardRenderer.png(s)
        val image=BitmapFactory.decodeByteArray(png,0,png.size)!!
        assertEquals(ints("image"),listOf(image.width,image.height))
        assertTrue((60..120 step 3).any { y -> (65..360 step 3).any { x -> image.getPixel(x,y)!=image.getPixel(0,0) } })
    }
    @Test fun testTC14Snapshot() {
        val demo=Workspace().demo(0)
        val w=demo.copy(revision=ints("revisions")[0].toLong(),recipes=listOf(RecipeImporter.text(str("ocr"))),
            lots=mapOf("flour|g" to Lot(qty="300",confirmed=true)),checked=setOf("0/"+demo.rows(0).first().signature))
        val restored=Workspace.decode(w.snapshot())
        assertEquals(w,restored)
        assertTrue(w.copy(revision=ints("revisions")[1].toLong()).conflict(restored))
        val changed=w.copy(meals=w.meals+("0/0/2" to Meal(Data.starters[4].id)))
        assertTrue(changed.changes(restored).any { Data.starters[4].title in it })
        assertTrue(runCatching { Workspace.decode("{}".encodeToByteArray()) }.isFailure)
        assertTrue(runCatching { Workspace.decode(byteArrayOf()) }.isFailure)
    }
    @Test fun testTC15Free() {
        val store=SubscriptionStore(RuntimeEnvironment.getApplication())
        assertFalse(store.pro)
        val w=Workspace()
        assertTrue(w.meals.isEmpty())
        assertEquals(3,w.demo(0).meals.size)
        assertTrue(w.demo(0).rows(0).isNotEmpty())
        store.close()
    }
    @Test fun testTC16Expiry() {
        val expected = "com.lauraco.panlio"
        val annual = listOf(Tier.annual.id)
        fun valid(state: Int = Purchase.PurchaseState.PURCHASED, acknowledged: Boolean = true,
                  products: List<String> = annual, packageName: String = expected) =
            SubscriptionStore.isValidSubscriptionPurchase(state, acknowledged, products, packageName, expected)
        assertTrue(valid())
        assertFalse(valid(acknowledged=false))
        assertFalse(valid(state=Purchase.PurchaseState.PENDING))
        assertFalse(valid(state=Purchase.PurchaseState.UNSPECIFIED_STATE))
        assertFalse(valid(packageName="com.example.other"))
        assertFalse(valid(products=listOf("com.lauraco.panlio.pro.monthly")))
        assertFalse(valid(products=listOf("com.lauraco.panlio.pro.lifetime")))
        assertFalse(valid(products=emptyList()))
        assertFalse(valid(products=annual + "other"))

        var q=Quota().committed(Action.web,0,false)
        assertEquals(0,q.web)
        listOf(Action.web,Action.scan,Action.bulk).forEachIndexed { i,a ->
            assertTrue(q.permits(a,false))
            q=q.committed(a,ints("quota")[i],false)
            assertFalse(q.permits(a,false))
            assertTrue(q.permits(a,true))
        }
        val w=Workspace(recipes=listOf(RecipeImporter.text(str("ocr"))),checked=setOf("14/butter")).demo(14).saveTemplate(14)
        val saved=w.snapshot()
        assertTrue(q.permits(Action.next,false,w.weekMeals(14).isNotEmpty()))
        assertFalse(q.permits(Action.next,false))
        assertFalse(q.permits(Action.save_week,false))
        assertEquals(w,Workspace.decode(saved))
    }
    @Test fun testTC17Store() {
        assertEquals(listOf("com.lauraco.panlio.pro.annual"),strings("products"))
        assertEquals(strings("products"),Tier.entries.map { it.id })
        assertEquals("subscribe",Tier.annual.cta(false))
        assertEquals("trial_cta",Tier.annual.cta(true))
        assertEquals("https://256btc.com/privacy/",privacyURL)
        assertEquals("https://play.google.com/about/play-terms/",termsURL)
        val app=RuntimeEnvironment.getApplication()
        listOf("legal","restore","manage","terms","privacy","free_plan").forEach { key ->
            val value=app.getString(stringIds.getValue(key))
            assertTrue(value.isNotBlank())
            if(key=="legal") assertTrue("24" in value)
        }
    }

    @Test fun testCulinaryUnits() {
        for (sample in matrix("culinary")) {
            for (i in 0..1) assertEquals(sample[i+2],GroceryMergeEngine.rebuild(pair(sample,i==1)).single().label)
        }
        val rows=Workspace().demo(0).rows(0)
        val labels=rows.associate { it.name to it.label }
        assertEquals("9 cloves",labels["garlic"])
        assertEquals("1 tsp",labels["oregano"])
        assertEquals("1 ½ tsp",labels["salt"])
        assertEquals("5 tbsp",labels["olive oil"])
        for (bad in listOf("4.9 ml","7.4 ml","73.9 ml","9 clove","2")) assertFalse(bad in labels.values)
        assertTrue(Data.starters.take(3).all { RecipeFilterEngine.tag(it,setOf("milk"))==MatchState.Matched })
    }

    @Test fun testProRowPrice() {
        assertEquals(450L,PantryBudgetEngine.purchase(null,Lot(price="4.50"),true).cost)
        val row=GroceryMergeEngine.rebuild(pair(matrix("exact")[0])).single()
        for (size in listOf(""," \n")) {
            val w=Workspace(lots=mapOf(row.id to Lot(size=size,price="4.50")))
            for (pro in listOf(true,false)) {
                val p=w.purchase(row,pro)
                assertTrue(p.priced)
                assertEquals(1L,p.packs)
                assertEquals(450L,p.cost)
            }
        }
    }

    @Test fun testKitchenRoundTrip() {
        val initial=Workspace().demo(0)
        val w=initial.copy(meals=initial.meals+("0/0/2" to Meal("panlio-1",1,2)),
            customItems=listOf(CustomGroceryItem(0,"Soap","2",price="3.25")))
        val copy=Workspace.decode(w.snapshot())
        assertEquals(w,copy)
        assertEquals(Rational(7),copy.rows(0).first { it.name=="garlic" }.amount)
        assertEquals(325L,copy.purchase(copy.rows(0).last(),true).cost)
        assertTrue(copy.rows(7).isEmpty())
        val tomato=IngredientParser.parse("2 (14 oz) cans diced tomatoes")
        assertEquals("tomatoes",tomato.name)
        assertEquals("14 oz",tomato.pack)
        assertEquals("can",tomato.unit)
        assertEquals(Rational(3,4),IngredientParser.parse("1/2 - 3/4 cup rice").high)
        assertEquals("g",IngredientParser.parse("flour").stockDimension)
        for (line in listOf("heavy whipping cream","shredded cheddar","shrimp paste")) {
            assertEquals(MatchState.Excluded,RecipeFilterEngine.tag(Recipe(ingredients=listOf(line)),setOf("milk","shellfish")))
        }
        val r=RecipeImporter.html(str("richHtml"))
        assertEquals("Chef’s – ½ & °",r.title)
        assertEquals(listOf(15,90,1),listOf(r.prepMinutes,r.cookMinutes,r.servings))
        assertEquals(listOf("1 cup milk"),r.ingredients)
        assertEquals(listOf("1 cup flour"),RecipeImporter.text("Bread\nPrep: 5\nCook: 10\n1 cup flour\nDirections:\nMix").ingredients)
        assertFalse(ShareCardRenderer.text(Workspace(),0,true).contains("1970"))
    }
}

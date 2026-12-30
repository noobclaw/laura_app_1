package com.lauraco.panlio

import androidx.compose.runtime.*
import androidx.compose.material3.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.animation.animateColorAsState

@Composable fun Kitchen.GroceryListView() {
    val aisles = !store.pro || mode=="aisles"
    val sections = rows.groupBy { row ->
        val lot=w.lots[row.id] ?: Lot()
        when {
            aisles -> row.aisle
            mode=="stores" -> lot.store.ifBlank { t("other") }
            else -> lot.zone.ifBlank { t("other") }
        }
    }
    val order = if (aisles) Data.catalog.aisles.filter { it in sections } else sections.keys.sorted()
    LazyColumn(Modifier.fillMaxSize(),contentPadding=PaddingValues(16.dp),verticalArrangement=Arrangement.spacedBy(12.dp)) {
        item {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(t("grocery_list"),Modifier.weight(1f),fontWeight=FontWeight.Bold,fontSize=26.sp)
                TextButton(onClick={ page="add_item" }) { Text("+ "+t("add_item")) }
            }
            Strip {
                listOf("aisles","stores","zones").forEach { key ->
                    Pill(if (key=="aisles") t(key) else lock(key),mode==key) {
                        if (key=="aisles" || gate(if (key=="stores") Action.stores else Action.zones)) mode=key
                    }
                }
                Pill(lock("pantry")+if (w.deduct && store.pro) " ✓" else "",store.pro && w.deduct) {
                    if (gate(Action.deduct)) update(w.copy(deduct=!w.deduct))
                }
            }
            if (rows.isEmpty()) Text(t("empty_list"))
        }
        items(order) { section ->
            Heading(if (aisles) t(section) else section)
            Tile {
                val groups=sections.getValue(section).groupBy { it.name }
                groups.entries.forEachIndexed { i,(name,parts) ->
                    if (i>0) HorizontalDivider(color=MaterialTheme.colorScheme.outline)
                    Text(parts.first().custom?.name ?: ingredient(name),fontWeight=FontWeight.Bold)
                    parts.forEach { row -> key(row.id) { GroceryLine(row,parts.size>1) } }
                    val density=Data.index[name]?.densityGramsPerUsCup
                    val on=name in w.estimates
                    if (density!=null && (on || parts.map { it.dimension }.containsAll(listOf("g","ml")))) {
                        Pill(if (on) t("estimated")+" · "+t("undo") else t("estimate")+" · $density g / "+t("us_cup")) {
                            update(w.copy(estimates=if (on) w.estimates-name else w.estimates+name))
                        }
                    }
                }
            }
        }
    }
}

@Composable private fun Kitchen.GroceryLine(row:GroceryRow,split:Boolean) {
    val key="$week/"+row.signature
    var show by remember { mutableStateOf(false) }
    val p=inventory.purchase(row,store.pro)
    val item=row.custom
    val ink by animateColorAsState(if (key in w.checked) muted else MaterialTheme.colorScheme.onSurface,label="checked")
    Row(verticalAlignment=Alignment.CenterVertically) {
        Checkbox(checked=key in w.checked,onCheckedChange={
            tap()
            update(w.copy(checked=if (it) w.checked+key else w.checked-key))
        },colors=CheckboxDefaults.colors(checkedColor=sage))
        Text(row.formatted(w.language)+if (item==null) " ⌄" else "",Modifier.weight(1f).clickable { show=!show },
            color=ink,textDecoration=if (key in w.checked) androidx.compose.ui.text.style.TextDecoration.LineThrough else null)
        Box(Modifier.clickable(enabled=item==null) { openLot(row.id) }) {
            Badge(p.cost?.let { money(it) } ?: t("unpriced"),if (p.priced) sage else honey)
        }
        if (item!=null) IconButton(onClick={ update(w.copy(customItems=w.customItems-item,checked=w.checked-key,lots=w.lots-row.id)) }) {
            Icon(Icons.Outlined.Delete,t("remove_item"))
        }
    }
    if (row.estimated) Badge(t("estimated"),honey)
    if (show || split || row.lines.map { it.pack }.distinct().size>1) {
        row.lines.filter { it.source.isNotBlank() }.forEach { line ->
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(line.quantity(w.language),Modifier.weight(1f),fontSize=13.sp)
                val title=Data.starters.firstOrNull { it.title==line.source }?.titleIn(w.language) ?: line.source
                Badge(title,MaterialTheme.colorScheme.onSurface)
            }
        }
    }
    inventory.lots[row.id]?.takeIf { it.confirmed && it.qty.isNotBlank() }?.let { Equation(row,it) }
}

@Composable fun Kitchen.ItemEditor() {
    var item by remember { mutableStateOf(CustomGroceryItem(week,"")) }
    Heading(t("add_item"))
    Field(t("title"),item.name) { item=item.copy(name=it) }
    Field(t("quantity"),item.qty,decimal=true) { item=item.copy(qty=it.replace(',','.')) }
    Strip {
        listOf("each","medium","g","kg","ml","l","cup","tbsp","tsp","lb","oz","can","bag","bunch","clove","slice","bottle","box").forEach { unit ->
            Pill(CulinaryUnitFormatter.measure(Rational(1),unit,w.language),item.unit==unit) { item=item.copy(unit=unit) }
        }
    }
    Strip { Data.catalog.aisles.forEach { aisle -> Pill(t(aisle),item.aisle==aisle) { item=item.copy(aisle=aisle) } } }
    Field(t("portion_price"),item.price,decimal=true) { item=item.copy(price=it) }
    MainButton(t("save"),item.valid) {
        if (update(w.copy(customItems=w.customItems+item.copy(name=item.name.trim())))) back()
    }
}

@Composable fun Kitchen.PantryView() {
    var input by remember { mutableStateOf("") }
    fun add(raw:String) {
        if (raw.isBlank()) return
        val item=Data.stock(raw,w.metric,w.language)
        val id=item.name+"|"+item.stockDimension
        val previous=w.lots[id] ?: Lot()
        val current=PantryBudgetEngine.quantity(previous.qty,item.stockDimension,w.metric) ?: Rational.zero
        val qty=item.amount?.let { (current+it).toString() } ?: previous.qty
        openLot(id,previous.copy(qty=qty,confirmed=true,confirmedDate=now()))
    }
    val groups=w.lots.filter { !it.key.startsWith("custom|") && it.value.qty.isNotBlank() }
        .entries.groupBy { Data.index[it.key.substringBefore('|')]?.aisle ?: "other" }
    LazyColumn(Modifier.fillMaxSize(),contentPadding=PaddingValues(16.dp),verticalArrangement=Arrangement.spacedBy(12.dp)) {
        item {
            Heading(t("pantry"))
            Row(verticalAlignment=Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { Field(t("ingredients"),input) { input=it } }
                Pill("＋") { add(input) }
            }
            if (groups.isEmpty()) Text(t("pantry_hint"),Modifier.padding(vertical=12.dp))
            Strip {
                listOf("olive oil","kosher salt","garlic","flour","eggs","rice","butter","onion").forEach { name ->
                    Pill("+ "+ingredient(name)) { add(name) }
                }
            }
            if (feedback.isNotEmpty()) Badge(t(feedback),sage)
        }
        items(Data.catalog.aisles.filter { it in groups }) { aisle ->
            Heading(t(aisle))
            Tile {
                groups.getValue(aisle).forEach { (id,lot) ->
                    Column(Modifier.fillMaxWidth().clickable { openLot(id) }.padding(vertical=6.dp)) {
                        val dim=id.substringAfter('|')
                        val qty=PantryBudgetEngine.quantity(lot.qty,dim,w.metric)
                        val amount=qty?.let { CulinaryUnitFormatter.format(it,dim,metric=w.metric,language=w.language) } ?: lot.qty
                        Text(ingredient(id.substringBefore('|'))+" · "+amount,fontWeight=FontWeight.Bold)
                        val stamp=if (lot.confirmedDate>0) " · "+timestamp(lot.confirmedDate) else ""
                        Text(t(if (lot.confirmed) "confirmed" else "unconfirmed")+stamp,fontSize=13.sp,color=if (lot.confirmed) sage else honey)
                        rows.firstOrNull { it.id==id }?.let { Equation(it,lot) }
                    }
                }
            }
        }
    }
}

@Composable private fun Kitchen.Equation(row:GroceryRow,lot:Lot) {
    val normalized=PantryBudgetEngine.normalized(lot,row.dimension,w.metric)
    val deduct=w.deduct && store.pro && lot.confirmed
    val result=PantryBudgetEngine.purchase(row.amount,normalized,deduct)
    fun format(n:Rational)=CulinaryUnitFormatter.format(n,row.dimension,row.lines.map { it.unit }.toSet(),w.metric,w.language)
    val pack=Rational.parse(normalized.size)
    val stock=format(Rational.parse(normalized.qty) ?: Rational.zero)
    val buy=if (pack==null) result.net?.let { format(it) } ?: "—" else result.packs.toString()+" × "+format(pack)+" "+t("pack_short")
    val sign=if (deduct) " − " else " · "
    Badge(t("required")+" "+row.formatted(w.language)+sign+t("pantry")+" "+stock+" → "+t("need")+" "+buy,sage)
}

@Composable fun Kitchen.LotEditor(id:String) {
    var lot by remember(id) { mutableStateOf(stockDraft ?: w.lots[id] ?: Lot(confirmed=true)) }
    val dim=id.substringAfter('|')
    val unit=Data.catalog.unitNames[w.language]?.get(dim)?.substringBefore('/') ?: dim
    Heading(ingredient(id.substringBefore('|')))
    Field(t("qty")+" · "+unit,lot.qty) { lot=lot.copy(qty=it) }
    Flag(t(if (lot.confirmed) "confirmed" else "unconfirmed"),lot.confirmed) { lot=lot.copy(confirmed=it) }
    Field(t("pack")+" · "+unit,lot.size) { lot=lot.copy(size=it) }
    Field(t(if (lot.size.isBlank()) "portion_price" else "price"),lot.price,decimal=true) { lot=lot.copy(price=it) }
    if (store.pro) {
        Field(t("stores"),lot.store) { lot=lot.copy(store=it) }
        Field(t("zones"),lot.zone) { lot=lot.copy(zone=it) }
    }
    val normalized=PantryBudgetEngine.normalized(lot,dim,w.metric)
    val invalid=(lot.qty.isNotBlank() && normalized.qty.isBlank()) || normalized.size in listOf("?","0")
    if (invalid) Badge(t("invalid_qty"),honey)
    fun save(value:Lot,checked:Set<String> = w.checked) {
        val confirmed=value.copy(confirmedDate=if (value.confirmed) now() else 0L)
        if (update(w.copy(lots=w.lots+(id to confirmed),checked=checked))) { feedback="updated"; back() }
    }
    rows.firstOrNull { it.id==id }?.let { row ->
        Equation(row,lot)
        val surplus=PantryBudgetEngine.purchase(row.amount,normalized,w.deduct && store.pro).surplus
        val key="$week/"+row.signature
        if (!invalid && week==Workspace.monday && surplus>Rational.zero && key !in w.checked) Pill(lock("surplus")) {
            if (gate(Action.deduct)) {
                val base=if (lot.confirmed && !w.deduct) Rational.parse(normalized.qty) ?: Rational.zero else Rational.zero
                save(lot.copy(qty=(base+surplus).toString(),confirmed=true),w.checked+key)
            }
        }
    }
    MainButton(t("save"),!invalid && (stockDraft==null || lot.qty.isNotBlank())) { save(lot) }
    Pill(t("remove_item")) { if (update(w.copy(lots=w.lots-id))) back() }
}

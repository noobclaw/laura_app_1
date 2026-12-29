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

@Composable fun Kitchen.ListFilters() {
    Column(Modifier.padding(horizontal=16.dp)) {
        Strip {
            listOf("aisles","stores","zones").forEach { key ->
                Pill(if(key=="aisles") t(key) else lock(key),mode==key) {
                    if(key=="aisles" || gate(if(key=="stores") Action.stores else Action.zones)) mode=key
                }
            }
        }
        Flag(lock("deduct"),store.pro && w.deduct) { if(gate(Action.deduct)) update(w.copy(deduct=it)) }
        if(!store.pro) Text(t("preview_qty").replace("{n}",rows.count { inventory.covered(it) }.toString()),fontSize=13.sp)
    }
}
@Composable fun Kitchen.GroceryListView() {
    Ledger()
    val sections=rows.groupBy { row ->
        val lot=w.lots[row.id] ?: Lot()
        when {
            !store.pro || mode=="aisles" -> t(row.aisle)
            mode=="stores" -> lot.store.ifBlank { t("other") }
            else -> lot.zone.ifBlank { t("other") }
        }
    }
    sections.toSortedMap().forEach { (section,items) ->
        Heading(section)
        items.groupBy { it.name }.forEach { (name,parts) ->
            Tile {
                Text(name.replaceFirstChar { it.uppercase() },fontWeight=FontWeight.Bold)
                parts.forEach { row -> key(row.id) { GroceryLine(row) } }
                val density=Data.index[name]?.densityGramsPerUsCup
                val on=name in w.estimates
                if(density!=null && (on || rows.filter { it.name==name }.map { it.dimension }.containsAll(listOf("g","ml")))) {
                    Pill(if(on) t("estimated")+" · "+t("undo") else t("estimate")+" · $density g / US cup") {
                        update(w.copy(estimates=if(on) w.estimates-name else w.estimates+name))
                    }
                }
            }
        }
    }
}
@Composable fun Kitchen.GroceryLine(row:GroceryRow) {
    val key="$week/"+row.signature
    var show by remember { mutableStateOf(false) }
    var edit by remember { mutableStateOf(false) }
    val p=inventory.purchase(row,store.pro)
    Row(verticalAlignment=Alignment.CenterVertically) {
        Checkbox(checked=key in w.checked,onCheckedChange={ update(w.copy(checked=if(it) w.checked+key else w.checked-key)) },colors=CheckboxDefaults.colors(checkedColor=sage))
        Text(row.label+" ⌄",Modifier.weight(1f).clickable { show=!show })
        Text(p.cost?.let { money(it) } ?: t("unpriced"),Modifier.background(honey.copy(alpha=.18f),RoundedCornerShape(16.dp)).clickable { edit=!edit }.padding(9.dp),fontSize=13.sp)
    }
    if(row.estimated) Text(t("estimated"),color=honey)
    if(store.pro && p.net!=null) {
        val count=if(p.packs>0) " · "+t("pack")+" × "+p.packs else ""
        Text(t("need")+" · "+p.net.display+" "+row.dimension+count,fontSize=13.sp)
    }
    if(show) row.lines.forEach { line -> Text(line.source+" · "+line.raw,Modifier.background(MaterialTheme.colorScheme.outline,RoundedCornerShape(15.dp)).padding(9.dp),fontSize=13.sp) }
    if(edit) LotEditor(row.id)
}
@Composable fun Kitchen.PantryView() {
    var input by remember { mutableStateOf("") }
    Heading(t("pantry"))
    Field(t("ingredients"),input) { input=it }
    Pill("＋") {
        val item=IngredientParser.parse(input,w.metric)
        val id=item.name+"|"+item.dimension
        if(input.isNotBlank() && id !in w.lots) update(w.copy(lots=w.lots+(id to Lot(qty=item.amount?.toString().orEmpty()))))
        input=""
    }
    w.lots.toSortedMap().forEach { (id,lot) ->
        var open by remember(id) { mutableStateOf(false) }
        Tile {
            Pill(id.replace("|"," · ")+" ⌄") { open=!open }
            Text(lot.qty+" "+t(if(lot.confirmed) "confirmed" else "unconfirmed"),color=if(lot.confirmed) sage else honey)
            if(lot.confirmedDate>0) Text(timestamp(lot.confirmedDate),fontSize=12.sp)
            if(open) {
                LotEditor(id)
                Pill(t("remove_item")) { update(w.copy(lots=w.lots-id)) }
            }
        }
    }
}
@Composable fun Kitchen.LotEditor(id:String) {
    val lot=w.lots[id] ?: Lot()
    val dim=id.substringAfter('|')
    fun save(x:Lot) { update(w.copy(lots=w.lots+(id to x))) }
    Field(t("qty")+" · "+dim,lot.qty) { save(lot.copy(qty=it,confirmedDate=if(lot.confirmed) now() else 0)) }
    Flag(t(if(lot.confirmed) "confirmed" else "unconfirmed"),lot.confirmed) { save(lot.copy(confirmed=it,confirmedDate=if(it) now() else 0)) }
    Field(t("pack")+" · "+dim,lot.size) { save(lot.copy(size=it)) }
    Field(t(if(!store.pro && lot.size.isBlank()) "portion_price" else "price"),lot.price) { save(lot.copy(price=it)) }
    if(store.pro) {
        Field(t("stores"),lot.store) { save(lot.copy(store=it)) }
        Field(t("zones"),lot.zone) { save(lot.copy(zone=it)) }
    }
    val row=rows.firstOrNull { it.id==id } ?: return
    val available=if(w.deduct) inventory.lots[id] ?: lot else lot
    val normalized=PantryBudgetEngine.normalized(available,dim,w.metric)
    val surplus=PantryBudgetEngine.purchase(row.amount,normalized,w.deduct && store.pro).surplus
    val key="$week/"+row.signature
    if(surplus>Rational.zero && key !in w.checked) Pill(lock("surplus")+" · "+surplus.display+" "+dim) {
        if(gate(Action.deduct)) {
            val base=if(lot.confirmed && !w.deduct) Rational.parse(normalized.qty) ?: Rational.zero else Rational.zero
            val x=lot.copy(qty=(base+surplus).toString(),confirmed=true,confirmedDate=now())
            update(w.copy(lots=w.lots+(id to x),checked=w.checked+key))
        }
    }
}

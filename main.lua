-- ============================================================
-- Перекрытие: двойная сетка с П-образным усилением торцов
-- ============================================================

function SetStyleParameterStates(parameters)
    local values = parameters:GetParameterValues()

    local useEdgeReinforcement = values.General.UseEdgeReinforcement
    parameters:GetParameterGroup("EdgeReinforcement"):SetVisible(useEdgeReinforcement ~= "none")

    local useMeshSupports = values.General.UseMeshSupports
    parameters:GetParameterGroup("MeshSupports"):SetVisible(useMeshSupports)
end

-- ============================================================
-- РАСЧЕТ СМЕЩЕНИЯ ДЛЯ UNIFORM РАСКЛАДКИ
-- ============================================================

function GetRebarDiameter(rebarStyleId)
    local style = GetRebarStyle(rebarStyleId)
    local params = style:GetParameterValues()
    return params.Diameter
end

function GetRebarRadius(rebarStyleId)
    return GetRebarDiameter(rebarStyleId) / 2
end

function GetUniformDisplacement(styleParameters, rebarStyleId)
    local clearCover = styleParameters.ClearCover
    
    local radius = GetRebarRadius(rebarStyleId)
    local freeEnd = 25
    local endCover = clearCover.Side or 25
    
    return endCover + freeEnd + radius
end

function CreateRebarRow(styleParameters, rebarStyleId, step, layoutMode)
    local layout
    
    if layoutMode == "Uniform" then
        local displacement = GetUniformDisplacement(styleParameters, rebarStyleId)
        layout = RebarRowUniformLayout(step, displacement)
    else
        layout = RebarRowEdgeProtectionLayout(step)
    end
    
    return RebarRowParameters(rebarStyleId, layout)
end

-- ============================================================
-- СОЗДАНИЕ СЕТКИ
-- ============================================================

function createMesh(styleParameters, rowsOrder)
    local general = styleParameters.General
    local layoutMode = general.LayoutMode or "EdgeProtection"
    
    local longitudinalRow = CreateRebarRow(
        styleParameters,
        general.LongitudinalRebarStyleId,
        general.LongitudinalStep,
        layoutMode
    )
    
    local transverseRow = CreateRebarRow(
        styleParameters,
        general.TransverseRebarStyleId,
        general.TransverseStep,
        layoutMode
    )

    local mesh = ReinforcingMeshParameters(longitudinalRow, transverseRow)
    
    if rowsOrder == "longitudinal" then
        mesh.RowsOrder = ReinforcingMeshRowsOrder.LongitudinalInFront
    else
        mesh.RowsOrder = ReinforcingMeshRowsOrder.TransverseInFront
    end
    
    return mesh
end

function meshParameters(styleParameters)
    local general = styleParameters.General
    
    local topMesh = createMesh(styleParameters, general.TopMeshRowsOrder)
    local bottomMesh = createMesh(styleParameters, general.BottomMeshRowsOrder)

    return DoubleReinforcingMeshParameters(topMesh, bottomMesh)
end

-- ============================================================
-- УСИЛЕНИЕ ГРАНЕЙ
-- ============================================================

function createEdgeReinforcement(styleParameters)
    local mode = styleParameters.General.UseEdgeReinforcement
    
    if mode == "none" then
        return nil
    end

    local params = styleParameters.EdgeReinforcement

    local uShaped = UShapedRebarParameters(
        params.RebarStyleId,
        1,
        params.LeftLegLength,
        params.RightLegLength
    )
    uShaped.BendingFactor = params.BendingFactor

    local placeBeforeRebar = params.PositionRelativeToRebar == "before"
    local layout = EdgeReinforcementRebarSyncLayout(placeBeforeRebar)

    local selectors = {}
    
    if mode == "all" or mode == "contour" then
        table.insert(selectors, ObjectSideSelector(FloorSide.Side))
    end
    
    if mode == "all" or mode == "openings" then
        table.insert(selectors, VoidingSelector(ModelObjectType.Hole))
        table.insert(selectors, VoidingSelector(ModelObjectType.Opening))
    end

    return EdgeReinforcementParameters(uShaped, layout, selectors)
end

-- ============================================================
-- ФИКСАТОРЫ СЕТКИ
-- ============================================================

function createSupports(styleParameters)
    local params = styleParameters.MeshSupports

    local chair = RebarChairParameters(
        params.RebarStyleId,
        params.BaseLength,
        params.LegLength,
        1
    )
    chair.BendingFactor = params.BendingFactor

    local layout = ReinforcingMeshSupportsDistanceLayout(
        params.HorizontalStep,
        params.VerticalStep
    )

    if params.UseChessOrder then
        layout.Displacements = {0, params.HorizontalStep / 2}
    end

    return ReinforcingMeshSupportsParameters(chair, layout)
end

-- ============================================================
-- ОСНОВНАЯ ФУНКЦИЯ
-- ============================================================

function CreateObjectReinforcement(object, styleParameters)
    local clearCoverRules = {
        { ObjectSideSelector(FloorSide.Top), styleParameters.ClearCover.Top },
        { ObjectSideSelector(FloorSide.Bottom), styleParameters.ClearCover.Bottom },
        { ObjectSideSelector(FloorSide.Side), styleParameters.ClearCover.Side },
        { VoidingSelector(ModelObjectType.Hole), styleParameters.ClearCover.OpeningCover },
        { VoidingSelector(ModelObjectType.Opening), styleParameters.ClearCover.OpeningCover }
    }

    local meshParams = meshParameters(styleParameters)

    if styleParameters.General.UseMeshSupports then
        meshParams.Supports = createSupports(styleParameters)
    end

    return CreateDoubleReinforcingMeshInBaseLayer(
        object,
        clearCoverRules,
        meshParams,
        createEdgeReinforcement(styleParameters)
    )
end